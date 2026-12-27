# Offline tests: Rscript tests/test.R   (from the project folder)
options(dba.testing = TRUE); source("run.R", encoding = "UTF-8")
eq <- function(a, b, what) if (!identical(a, b)) stop(what, ": got ", paste(a, collapse = ","), ", wanted ", paste(b, collapse = ","))
q <- list("Y stol" = 1L, "6 stk. olieret eg Y-stol" = 6L, "2 x Louis Poulsen PH 5" = 2L, "8 sorte Y-stole med hynde" = 8L,
  "Y stole, eg" = NA_integer_, "Wegner Y-stol CH24" = 1L, "7er stol" = 1L, "Fire Y-stole" = 4L, "PH 5 pendel 1963" = 1L,
  "Y stol i eg x 2" = 2L, "Spisebord 200 x 100 cm" = 1L, "Y-stole, 6 stk., bøg" = 6L)
for (n in names(q)) eq(quantity(n), q[[n]], paste("quantity:", n))
r <- list("Hynder til y-stol" = TRUE, "Y-stol + original læderhynde" = FALSE, "4 Y-stole med 4 sorte læder hynder" = FALSE,
  "RESERVERET PH 5" = TRUE, "Y-stol til reparation" = TRUE, "Wegner y stol hynde, Læder" = TRUE,
  "Hynde til CH24 og Y-stol" = TRUE, "Y-stol, sort" = FALSE, "PH 5 kopi" = TRUE)
for (n in names(r)) eq(is_rejected(n), r[[n]], paste("rejected:", n))
m <- read_models()
hit <- function(t) m$model[mapply(function(i, e) matches_model(t, i, e), m$include, m$exclude)]
eq(hit("Wegner Y-Stol CH24 - eg"), "Wegner CH24 Y-stol", "model")
eq(hit("Louis Poulsen PH 5 pendel"), "PH 5 pendel", "model")
eq(hit("PH 5-4½ - Pendel"), character(), "model")
eq(hit("Arne Jacobsen Ægget lænestol"), "Jacobsen Ægget", "model")
for (x in list(c("4.680 kr.", 4680), c("Kr. 950", 950), c("12.500,- kr", 12500), c("1 200 DKK", 1200), c("PH 5", NA)))
  eq(find_price(x[1]), as.numeric(x[2]), paste("price:", x[1]))

# Invented alert mails: the real layout has not been seen yet
card <- function(id, t, p, wrap = FALSE) {
  u <- paste0("https://www.dba.dk/recommerce/forsale/item/", id); if (wrap) u <- paste0("https://click.example/?u=", utils::URLencode(u, reserved = TRUE))
  sprintf("<tr><td><a href='%s'><img src='https://images.dbastatic.dk/%s'></a></td><td><a href='%s'>%s</a><p>%s kr.</p><p>Aarhus C</p><a href='%s'>Se annonce</a></td></tr>", u, id, u, t, p, u)
}
eml <- function(cards, enc = "base64") {
  h <- paste0("<html><body><table>", paste(cards, collapse = ""), "</table><a href='https://www.dba.dk/'>DBA</a></body></html>")
  body <- if (enc == "base64") jsonlite::base64_enc(charToRaw(enc2utf8(h))) else {
    b <- as.character(charToRaw(enc2utf8(h))); x <- ifelse(b == "3d" | b > "7f", paste0("=", toupper(b)), vapply(b, function(k) rawToChar(as.raw(strtoi(k, 16L))), ""))
    paste(vapply(split(x, ceiling(seq_along(x) / 20)), paste, "", collapse = ""), collapse = "=\n") }
  paste0("Subject: Nye annoncer\nContent-Type: multipart/alternative;\n boundary=\"b1\"\n\n--b1\nContent-Type: text/plain\n\nhej\n--b1\n",
         "Content-Type: text/html; charset=utf-8\nContent-Transfer-Encoding: ", enc, "\n\n", body, "\n--b1--\n")
}
for (e in c("base64", "quoted-printable")) {
  a <- parse_alert(charToRaw(eml(c(card("1000001", "Y-stol i bøg", "1.500"), card("1000002", "PH 5 pendel", "900", TRUE)), e)))
  eq(a$id, c("1000001", "1000002"), e); eq(a$title, c("Y-stol i bøg", "PH 5 pendel"), e); eq(a$price, c(1500, 900), e); eq(a$location[1], "Aarhus C", e)
}
eq(nrow(parse_alert(charToRaw("Subject: x\n\nhello\n"))), 0L, "plain mail")

mails <- c(lapply(1:12, function(i) eml(card(1000100 + i, paste("Y-stol nr", letters[i]), format(3000 + 50 * i)))),
  list(eml(card("1000200", "Y-stol i bøg", "1.500")), eml(card("1000201", "Y-stol", "1")), eml(card("1000202", "Hynder til y-stol", "400")),
       eml(card("1000203", "4 stk Y-stole <b>", "5.600")), "Subject: Velkommen\n\nIngen annoncer\n"))
moved <- numeric()
real_open <- open_mailbox
open_mailbox <- function(s) list(validity = function() 1, uids = function(a) which(seq_along(mails) > a),
  fetch = function(u) charToRaw(mails[[u]]), trash = function(u) moved <<- u)
s <- settings; s$find_links <- FALSE; s$mail_user <- "x"; s$data_dir <- tempfile(); s$ntfy_topic <- ""
d <- suppressMessages(run(s)); eq(sort(d$id), c("1000200", "1000203"), "deals"); eq(length(moved), 0L, "trash is off by default")
s$trash_when_saved <- TRUE
eq(nrow(suppressMessages(run(s))), 0L, "no repeats"); eq(moved, as.numeric(1:16), "only understood mails are trashed")
eq(length(list.files(file.path(s$data_dir, "unread"))), 1L, "copy of the unread mail")
eq(nrow(read.csv(file.path(s$data_dir, "deals.csv"))), 2L, "report keeps recent deals")

# Notifications: texts as DBA really sends them
real <- list(c("TEAK", "450 kr. - Samsung The Frame TV-ramme 55”, lyst trælook / teak"),
  c("reol sjælland", "350 kr. - Billy oxberg reol"),
  c("hvid skal stol sjælland", "200 kr. - Schou Denmark rundt barbord Ø80 cm, hvid/sort, sammenklappeligt"),
  c("Møbler og indretning, Kort: 1500", "1.600 kr. - Komplet Dansk Design Spisebordssæt! Magnus Olesen bord + 4 flotte stole i egetræ"))
msg <- function(t, b) as.character(jsonlite::toJSON(list(title = t, body = b), auto_unbox = TRUE))
n4 <- parse_notification(msg(real[[4]][1], real[[4]][2]))
eq(n4$price, 1600, "thousands"); eq(n4$title, sub("^1.600 kr. - ", "", real[[4]][2]), "ad title")
n5 <- parse_notification('{"body ":"5.000 kr. - Pia Chair dk3","title ":"skal stol sjælland","extra ":""}')   # as first received
eq(n5$title, "Pia Chair dk3", "field names with a space"); eq(n5$price, 5000, "field names with a space")
eq(is.null(parse_notification("")), TRUE, "empty notification")
eq(is.na(parse_notification(msg("x", "Gratis sofa"))$price), TRUE, "no price")
ad1 <- cbind(id = "n:1", parse_notification(msg("x", "1.599 kr. - GUBI C-Chair Outdoor (6 stk. haves – spar stort!)")))
eq(ad_url(ad1), "https://www.dba.dk/recommerce/forsale/search?q=GUBI%20C%20Chair%20Outdoor%206%20stk%20haves%20spar%20stort&price_from=1599&price_to=1599&sort=PUBLISHED_DESC", "search link")
ln <- function(u) parse_notification(sprintf('{"title":"x","body":"5 kr. - Spejl","url":"%s"}', u))$link
eq(ln("https://www.dba.dk/recommerce/forsale/item/1"), "https://www.dba.dk/recommerce/forsale/item/1", "link from phone")
eq(ln("https://evil.example/dba.dk/"), NA_character_, "only DBA links"); eq(ln(""), NA_character_, "empty link")
s2 <- s; s2$data_dir <- tempfile()
m2 <- c(vapply(real, function(r) msg(r[1], r[2]), ""), "not json", msg("Wegner y-stol", "300 kr. - Hvid havestol"),  # agent name must not match
  msg("stol", "2.000 kr. - Y-stol i eg"), msg("stol", "400 kr. - Hynder til Wegner stol"))
d <- suppressMessages(run(s2, mail = FALSE, msgs = m2)); l <- attr(d, "looks")
eq(nrow(d), 0L, "no verdict without history"); eq(l$why, c("Magnus Olesen", "Wegner CH24 Y-stol, no price history yet"), "looks")
m3 <- c(msg("Annonceagent", "1.400 kr. - Y-stol i sæbet eg"), msg("Wegner", "1.400 kr. - Y-stol i sæbet eg"))
eq(suppressMessages(run(s, mail = FALSE, msgs = m3))$price, 1400, "notification deal, once")
eq(nrow(suppressMessages(run(s, mail = FALSE, msgs = m3))), 0L, "same messages again are not reported again")
mails <- c(mails, eml(card("1000300", "Y-stol i sæbet eg", "1.400")))
eq(nrow(suppressMessages(run(s))), 0L, "same ad by email is not reported again")
open_mailbox <- real_open

# Direct links, against an invented page in the shape of DBA's
page <- function(...) { j <- jsonlite::toJSON(list(queries = list(list(state = list(data = list(1))), list(state = list(data = list(docs = list(...)))))), auto_unbox = TRUE)
  paste0("<script type='application/json'>", gsub("\n", "", jsonlite::base64_enc(charToRaw(enc2utf8(j)))), "</script>") }
doc <- function(id, t, p, age = 0) list(id = id, heading = t, price = list(amount = p), location = "Odense", timestamp = (1.8e9 - age) * 1000)
s$find_links <- TRUE; s$link_pause <- 0; s$links_per_hour <- 3; con <- open_db(tempfile()); asked <- character()
f <- function(...) add_links(con, data.frame(id = "n:1", title = "Y-stol i bøg", price = 1500, location = NA_character_,
  url = ad_url(data.frame(id = "n:1", title = "Y-stol i bøg", price = 1500, link = NA_character_))), s, 1.8e9,
  function(u) { asked <<- c(asked, u); list(...) })
d <- f(status = 200, html = page(doc("11111111", "Y-stol i bøg", 1500), doc("22222222", "Y-stol sort", 1500)))
eq(d$url, "https://www.dba.dk/recommerce/forsale/item/11111111", "direct link"); eq(d$location, "Odense", "location")
eq(grepl("sort=", asked), FALSE, "unsorted lookup")
eq(grepl("/search?", f(status = 200, html = page(doc("1", "Y-stol i bøg", 1500), doc("2", "Y-stol i bøg", 1500)))$url, fixed = TRUE), TRUE, "two candidates: search link")
eq(grepl("/item/2$", f(status = 200, html = page(doc("1", "Y-stol i bøg", 1500, 9e4), doc("2", "Y-stol i bøg", 1500)))$url), TRUE, "newest of two")
f(status = 200, html = page()); eq(length(asked), 3L, "hourly cap")
DBI::dbExecute(con, "DELETE FROM lookups"); s$links_per_hour <- 99
suppressMessages(f(status = 403, html = "")); f(status = 200, html = page()); eq(length(asked), 4L, "stops after a refusal")
s$find_links <- FALSE; f(status = 200, html = page()); eq(length(asked), 4L, "switch off"); DBI::dbDisconnect(con)
cat("All tests passed\n")
