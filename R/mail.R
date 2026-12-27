# Reading the alert label over IMAP. Nothing outside s$label is touched.

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a

open_mailbox <- function(s) {
  if (!nzchar(s$mail_user) || !nzchar(s$mail_password))
    stop("Set DBA_MAIL_USER and DBA_MAIL_PASSWORD in the .Renviron file first.")
  h <- curl::new_handle()
  box <- paste0(s$imap_url, "/", curl::curl_escape(s$label))
  call <- function(url, command = NULL) {
    curl::handle_reset(h)
    curl::handle_setopt(h, username = s$mail_user, password = s$mail_password, connecttimeout = 30, timeout = 120)
    if (!is.null(command)) curl::handle_setopt(h, customrequest = command)
    curl::curl_fetch_memory(url, handle = h)$content
  }
  text <- function(url, command) rawToChar(call(url, command))
  list(
    validity = function() {
      x <- text(s$imap_url, sprintf('STATUS "%s" (UIDVALIDITY)', s$label))
      as.numeric(sub(".*UIDVALIDITY (\\d+).*", "\\1", gsub("[\r\n]", " ", x)))
    },
    uids = function(after) {
      x <- text(box, sprintf("UID SEARCH UID %.0f:*", after + 1))
      u <- as.numeric(regmatches(x, gregexpr("\\d+", x))[[1]])
      sort(u[u > after])      # "n:*" always returns the newest mail, even an old one
    },
    fetch = function(uid) call(sprintf("%s;UID=%.0f", box, uid)),
    trash = function(uids) {
      l <- strsplit(text(s$imap_url, 'LIST "" "*"'), "\r?\n")[[1]]
      l <- l[grepl("\\Trash", l, fixed = TRUE)]
      if (length(l) != 1) stop("Could not identify the trash folder; nothing moved.")
      folder <- sub('.*\\) (?:"[^"]*"|NIL) "?([^"]*)"?\\s*$', "\\1", l, perl = TRUE)
      for (chunk in split(uids, ceiling(seq_along(uids) / 200)))
        text(box, sprintf('UID MOVE %s "%s"', paste(sprintf("%.0f", chunk), collapse = ","), folder))
    })
}

# --- MIME -------------------------------------------------------------------

split_head <- function(lines) {
  i <- which(lines == "")[1]
  if (is.na(i)) i <- length(lines) + 1
  head <- lines[seq_len(i - 1)]
  fold <- grepl("^[ \t]", head)
  h <- character()
  for (k in seq_along(head)) if (fold[k] && length(h)) h[length(h)] <- paste(h[length(h)], trimws(head[k])) else h <- c(h, head[k])
  list(head = h, body = lines[seq_along(lines) > i])
}
header <- function(h, name) {
  x <- h[grepl(paste0("^", name, ":"), h, ignore.case = TRUE)][1]
  if (is.na(x)) "" else trimws(sub("^[^:]*:", "", x))
}
param <- function(x, name) {
  m <- regmatches(x, regexec(paste0(name, '="?([^";]+)"?'), x, ignore.case = TRUE))[[1]]
  if (length(m) > 1) trimws(m[2]) else ""
}
decode_qp <- function(lines) {
  soft <- grepl("=[ \t]*$", lines)
  b <- charToRaw(paste0(sub("=[ \t]*$", "", lines), ifelse(soft, "", "\n"), collapse = ""))
  eq <- which(b == as.raw(0x3d))
  hex <- vapply(eq, function(i) if (i + 2 <= length(b)) suppressWarnings(strtoi(rawToChar(b[i + 1:2]), 16L)) else NA_integer_, 1L)
  eq <- eq[!is.na(hex)]; hex <- hex[!is.na(hex)]
  if (!length(eq)) return(b)
  b[eq] <- as.raw(hex)
  b[-c(eq + 1, eq + 2)]
}

# Body of the first part of the wanted type, as UTF-8 text; NULL if absent
mail_part <- function(lines, type = "text/html") {
  p <- split_head(lines)
  ct <- header(p$head, "Content-Type"); if (!nzchar(ct)) ct <- "text/plain"
  if (grepl("^multipart/", ct, ignore.case = TRUE)) {
    b <- paste0("--", param(ct, "boundary"))
    at <- which(startsWith(p$body, b))
    for (k in seq_len(max(length(at) - 1, 0))) {
      sub <- mail_part(p$body[seq(at[k] + 1, length.out = at[k + 1] - at[k] - 1)], type)
      if (!is.null(sub)) return(sub)
    }
    return(NULL)
  }
  if (!startsWith(tolower(ct), type)) return(NULL)
  enc <- tolower(header(p$head, "Content-Transfer-Encoding"))
  raw <- if (enc == "base64") jsonlite::base64_dec(paste(p$body, collapse = ""))
         else if (enc == "quoted-printable") decode_qp(p$body)
         else charToRaw(paste(p$body, collapse = "\n"))
  cs <- param(ct, "charset"); if (!nzchar(cs)) cs <- "UTF-8"
  iconv(list(raw), cs, "UTF-8", sub = "?")
}

mail_lines <- function(raw) strsplit(rawToChar(raw[raw != as.raw(0)]), "\r?\n", useBytes = TRUE)[[1]]

# --- Listings inside an alert -------------------------------------------------

PRICE <- "(?<![\\d.])(\\d{1,3}(?:[. ]\\d{3})+|\\d+)(?:,(?:\\d{2}|-))? ?(?:kr|dkk)\\b|\\b(?:kr|dkk)\\.? ?(\\d{1,3}(?:[. ]\\d{3})+|\\d+)"
GENERIC <- "^(se (hele )?annonce\\w*|vis (annonce\\w*|mere)|se mere|laes mere|gaa til annonce\\w*|koeb nu|fiks faerdig|privat|forhandler|nyhed|ny annonce|til salg)$"

find_price <- function(x) {
  x <- gsub("\u00a0", " ", x)
  m <- regmatches(x, regexec(PRICE, x, perl = TRUE, ignore.case = TRUE))[[1]]
  if (!length(m)) return(NA_real_)
  as.numeric(gsub("[. ]", "", m[nzchar(m)][2]))
}

# Ad number from a link, including links wrapped in a click tracker
link_id <- function(href) {
  for (i in 1:2) href <- tryCatch(utils::URLdecode(href), error = function(e) href, warning = function(w) href)
  m <- regmatches(href, regexec("(?:/item/|/id-|[?&]adId=)(\\d{6,})", href, perl = TRUE))[[1]]
  if (length(m)) m[2] else NA_character_
}

parse_alert <- function(raw) {
  none <- data.frame(id = character(), title = character(), price = numeric(),
                     location = character(), image = character(), link = character(), stringsAsFactors = FALSE)
  html <- mail_part(mail_lines(raw))
  if (is.null(html) || is.na(html) || !nzchar(html)) return(none)
  doc <- xml2::read_html(charToRaw(enc2utf8(html)), encoding = "UTF-8")
  xml2::xml_remove(xml2::xml_find_all(doc, "//style|//script|//head"))
  links <- xml2::xml_find_all(doc, "//a[@href]")
  ids <- vapply(xml2::xml_attr(links, "href"), link_id, "", USE.NAMES = FALSE)
  rows <- lapply(unique(ids[!is.na(ids)]), function(id) {
    # Smallest block around the link that has a price and no other ad in it
    card <- links[[which(ids == id)[1]]]
    repeat {
      if (!is.na(find_price(xml2::xml_text(card)))) break
      up <- xml2::xml_parent(card)
      if (inherits(up, "xml_missing") || xml2::xml_name(up) %in% c("html", "")) break
      inner <- vapply(xml2::xml_attr(xml2::xml_find_all(up, ".//a[@href]"), "href"), link_id, "")
      if (any(!is.na(inner) & inner != id)) break
      card <- up
    }
    clean <- function(n) { t <- trimws(gsub("[\\s\u00a0]+", " ", xml2::xml_text(n), perl = TRUE)); t[nzchar(t)] }
    pick <- function(t) t[is.na(vapply(t, function(v) if (nchar(v) < 25) find_price(v) else NA_real_, 1)) &
                          !grepl(GENERIC, normalise(t)) & grepl("[[:alpha:]]", t)]
    mine <- links[!is.na(ids) & ids == id]
    in_link <- pick(clean(xml2::xml_find_all(mine, ".//text()")))
    alt <- pick(xml2::xml_attr(xml2::xml_find_all(mine, ".//img[@alt]"), "alt"))
    around <- pick(clean(xml2::xml_find_all(card, ".//text()")))
    title <- c(in_link[order(-nchar(in_link))], alt, around)[1]
    img <- xml2::xml_attr(xml2::xml_find_all(card, ".//img[contains(@src,'dbastatic')]"), "src")
    data.frame(id = id, title = title, price = find_price(xml2::xml_text(card)),
               location = setdiff(around, title)[1], image = img[1], link = NA_character_, stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, c(list(none), rows))
  out[!is.na(out$title), , drop = FALSE]
}

# Link for one ad. Notifications carry no ad number, so unless the phone sent a link, open a DBA
# search for the same title at exactly the same price, newest first. R/lookup.R may replace it with a direct link.
ad_url <- function(a) {
  if (!is.na(a$link)) return(a$link)
  if (!startsWith(as.character(a$id), "n:")) return(paste0("https://www.dba.dk/recommerce/forsale/item/", a$id))
  words <- trimws(gsub("[^[:alnum:]]+", " ", enc2utf8(a$title)))
  price <- if (is.na(a$price)) "" else sprintf("&price_from=%.0f&price_to=%.0f", a$price, a$price)
  paste0("https://www.dba.dk/recommerce/forsale/search?q=", utils::URLencode(words, reserved = TRUE), price, "&sort=PUBLISHED_DESC")
}
