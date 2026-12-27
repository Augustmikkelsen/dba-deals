# Usage: Rscript run.R         collect waiting notifications (and new alert emails) once
#        Rscript run.R watch   keep collecting every few seconds; started by cron
args <- grep("^--file=", commandArgs(FALSE), value = TRUE)
if (length(args) && grepl("run[.]R$", args[1])) setwd(dirname(normalizePath(sub("^--file=", "", args[1]))))
if (!l10n_info()[["UTF-8"]])   # cron often starts R without a UTF-8 locale
  for (l in c("C.UTF-8", "da_DK.UTF-8", "en_US.UTF-8")) if (nzchar(suppressWarnings(Sys.setlocale("LC_CTYPE", l)))) break
if (file.exists(".Renviron")) readRenviron(".Renviron")

source("settings.R", encoding = "UTF-8")
for (f in c("text", "mail", "notify", "store", "score", "lookup", "report")) source(file.path("R", paste0(f, ".R")), encoding = "UTF-8")

read_models <- function() utils::read.csv("models.csv", stringsAsFactors = FALSE, encoding = "UTF-8", na.strings = "",
  colClasses = c(floor = "numeric", ceiling = "numeric", ref_price = "numeric"))

match_ads <- function(got, models) {
  out <- NULL
  for (i in seq_len(nrow(models))) if (NROW(got)) {
    k <- got[matches_model(got$title, models$include[i], models$exclude[i]) & !is.na(got$price), , drop = FALSE]
    if (nrow(k)) { k$model <- models$model[i]; k$qty <- quantity(k$title); out <- rbind(out, k) }
  }
  out
}

run <- function(s = settings, now = as.numeric(Sys.time()), mail = TRUE, msgs = character()) {
  models <- read_models()
  makers <- utils::read.csv("makers.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
  con <- open_db(s$data_dir); on.exit(DBI::dbDisconnect(con))
  ads <- NULL; unread <- 0

  # 1a. Notifications: the fast source
  if (length(msgs)) {        # raw copy, useful if DBA changes the wording
    dir.create(s$data_dir, showWarnings = FALSE)
    cat(enc2utf8(msgs), file = file.path(s$data_dir, "notifications.log"), sep = "\n", append = TRUE)
  }
  inbox <- read_messages(msgs, now)
  k <- match_ads(inbox$ads, models)
  if (!is.null(k)) save_ads(con, k, now)
  ads <- k; all <- inbox$ads

  # 1b. Alert emails: slower, but they fill the price history
  todo <- numeric()
  mail <- mail && nzchar(s$mail_user)
  if (mail) {
    box <- open_mailbox(s)
    v <- box$validity()
    todo <- utils::head(box$uids(last_uid(con, v)), s$max_mails)
  }
  for (uid in todo) {
    raw <- box$fetch(uid)
    got <- tryCatch(parse_alert(raw), error = function(e) NULL)
    n <- NROW(got)
    if (n == 0) {              # keep a copy so the parser can be fixed
      unread <- unread + 1
      dir.create(file.path(s$data_dir, "unread"), showWarnings = FALSE)
      if (unread <= 20) writeBin(raw, file.path(s$data_dir, "unread", sprintf("%.0f.eml", uid)))
    }
    k <- match_ads(got, models)
    if (!is.null(k)) k <- k[!already_notified(con, k, now), , drop = FALSE]
    DBI::dbWithTransaction(con, {
      if (NROW(k)) save_ads(con, k, now)
      save_mail(con, v, uid, n)
    })
    ads <- rbind(ads, k)
    if (n) { got <- got[!is.na(got$price), , drop = FALSE]; all <- rbind(all, got[!already_notified(con, got, now), , drop = FALSE]) }
  }

  # 2. Score them against the price history
  judged <- character()
  found <- lapply(seq_len(nrow(models)), function(i) {
    a <- ads[ads$model == models$model[i], , drop = FALSE]
    if (is.null(a) || !nrow(a)) return(NULL)
    a <- a[!duplicated(a$id, fromLast = TRUE), , drop = FALSE]
    hist <- DBI::dbGetQuery(con, "SELECT * FROM ads WHERE model = ? AND last_seen > ?",
                            params = list(models$model[i], now - s$comps_days * 86400))
    if (has_history(hist, models[i, ], s)) judged <<- c(judged, models$model[i])
    find_deals(a, hist, models[i, ], s)
  })
  deals <- do.call(rbind, found)
  deals <- if (is.null(deals)) data.frame() else deals[order(-deals$est_profit), ]
  if (nrow(deals)) deals <- deals[!duplicated(deals$id), ]
  deals <- only_new(con, deals)
  looks <- find_looks(all, judged, models, makers, s)
  if (nrow(looks)) looks <- looks[!looks$id %in% deals$id, , drop = FALSE]
  looks <- only_new(con, looks, "looks")
  deals <- add_links(con, deals, s, now)
  looks <- add_links(con, looks, s, now)
  save_deals(con, deals, now)
  save_deals(con, looks, now, "looks")
  since <- now - s$report_days * 86400
  write_report(recent_deals(con, since), recent_looks(con, since), s, now)
  push(deals, looks, s)

  # 3. Tidy up: only alerts whose listings were saved
  if (mail && isTRUE(s$trash_when_saved)) {
    done <- DBI::dbGetQuery(con, "SELECT uid FROM mails WHERE validity = ? AND listings > 0 AND trashed = 0", params = list(v))$uid
    if (length(done)) {
      box$trash(done)
      DBI::dbExecute(con, "UPDATE mails SET trashed = 1 WHERE validity = ? AND listings > 0", params = list(v))
    }
  }
  message(sprintf("%s  %d notifications, %d mails, %d not understood, %d matching ads, %d new deals, %d worth a look",
                  format(Sys.time(), "%Y-%m-%d %H:%M"), length(msgs), length(todo), unread + inbox$failed, NROW(ads), nrow(deals), nrow(looks)))
  invisible(structure(deals, looks = looks))
}

collect <- function(s, mail) {
  msgs <- if (nzchar(s$upstash_url)) queue_fetch(s) else character()
  if (length(msgs) || (mail && nzchar(s$mail_user))) run(s, mail = mail, msgs = msgs)
  queue_done(s, length(msgs))
  length(msgs)
}

watch <- function(s) {
  if (!nzchar(s$upstash_url) || !nzchar(s$upstash_token)) stop("Set UPSTASH_REDIS_REST_URL and UPSTASH_REDIS_REST_TOKEN in the .Renviron file first.")
  next_mail <- 0
  repeat {
    due <- Sys.time() > next_mail
    ok <- tryCatch({ collect(s, mail = due); TRUE },
                   error = function(e) { message(format(Sys.time(), "%Y-%m-%d %H:%M "), conditionMessage(e)); FALSE })
    if (due) next_mail <- Sys.time() + 3600
    Sys.sleep(if (ok) s$poll_seconds else 60)
  }
}

if (!isTRUE(getOption("dba.testing"))) if ("watch" %in% commandArgs(TRUE)) watch(settings) else {
  n <- collect(settings, mail = TRUE)
  message(n, " notifications collected. Report: ", file.path(settings$data_dir, "deals.html"))
}
