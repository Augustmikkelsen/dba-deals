# Notifications from the iPhone. The phone adds each one to a list on Upstash (a small
# hosted Redis database) and this server collects them, so nothing connects to the server.
# A message is JSON: {"title": ..., "body": ...}, and "url" if the phone can supply the ad's link
# DBA puts the annonceagent's own name in the title and "1.600 kr. - Ad title" in the body,
# so only the body is read. A search called "teak" must not make every hit look like teak.

upstash <- function(s, command, token = s$upstash_token) {
  resp <- httr2::request(s$upstash_url) |>
    httr2::req_auth_bearer_token(token) |>
    httr2::req_body_json(as.list(command)) |>
    httr2::req_timeout(30) |>
    httr2::req_error(is_error = function(resp) FALSE) |>
    httr2::req_perform()
  out <- tryCatch(httr2::resp_body_json(resp, check_type = FALSE), error = function(e) NULL)
  if (httr2::resp_status(resp) >= 400 || !is.null(out$error))
    stop("Upstash: HTTP ", httr2::resp_status(resp), " ", substr(paste(out$error), 1, 200))
  out$result
}

# Messages stay on Upstash until queue_done(), so a crash or a stopped server loses nothing
queue_fetch <- function(s) {
  if (!nzchar(s$upstash_url) || !nzchar(s$upstash_token)) stop("Set UPSTASH_REDIS_REST_URL and UPSTASH_REDIS_REST_TOKEN in the .Renviron file first.")
  vapply(upstash(s, list("LRANGE", s$queue, "0", "499")), as.character, "")
}
queue_done <- function(s, n) if (n > 0) upstash(s, list("LTRIM", s$queue, as.character(n), "-1"))

parse_notification <- function(msg) {
  m <- tryCatch(as.list(jsonlite::fromJSON(msg)), error = function(e) NULL)
  if (!length(names(m))) return(NULL)
  names(m) <- tolower(trimws(names(m)))     # the iPhone keyboard likes to add a space after a word
  x <- m$body; link <- as.character(m$url)
  if (length(link) != 1 || !grepl("^https://(www[.])?dba[.]dk/", link)) link <- NA_character_
  if (!is.character(x) || length(x) != 1) return(NULL)
  x <- trimws(gsub("[\\s\u00a0]+", " ", enc2utf8(x), perl = TRUE))
  m <- regmatches(x, regexec("^(\\d{1,3}(?:[. ]\\d{3})+|\\d+)(?:,\\d{2})? ?kr[.]? ?[-\u2013\u2014] ?(.+)$", x, perl = TRUE, ignore.case = TRUE))[[1]]
  if (length(m)) { price <- as.numeric(gsub("[. ]", "", m[2])); x <- m[3] } else price <- NA_real_
  if (!grepl("[[:alpha:]]{2}", x)) return(NULL)
  data.frame(title = x, price = price, location = NA_character_, image = NA_character_, link = link, stringsAsFactors = FALSE)
}

ad_key <- function(title, price) paste(normalise(title), price)

# One id per ad text, price and day: the same ad arriving through two agents counts once
read_messages <- function(msgs, now) {
  got <- lapply(msgs, parse_notification)
  ads <- do.call(rbind, got)
  if (!is.null(ads)) {
    ads$id <- paste0("n:", format(as.POSIXct(now, origin = "1970-01-01", tz = "Europe/Copenhagen"), "%Y%m%d"), ":", ad_key(ads$title, ads$price))
    ads <- ads[!duplicated(ads$id), c("id", "title", "price", "location", "image", "link")]
  }
  list(ads = ads, failed = sum(vapply(got, is.null, logical(1))))
}
