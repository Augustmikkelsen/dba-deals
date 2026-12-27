# Direct link for a find: one DBA search for its title and exact price, then the matching ad's address.
# Only for ads the bot is about to alert on, within the limits in settings.R. If DBA refuses a
# request, lookups stop for a day and alerts fall back to the search link. Nothing is retried.

parse_search <- function(html) {
  nodes <- xml2::xml_find_all(xml2::read_html(html), "//script[@type='application/json']")
  for (txt in trimws(xml2::xml_text(nodes))) {
    if (!startsWith(txt, "eyJ")) next
    j <- tryCatch({
      raw <- rawToChar(jsonlite::base64_dec(txt)); Encoding(raw) <- "UTF-8"
      jsonlite::fromJSON(raw, simplifyVector = FALSE)
    }, error = function(e) NULL)
    for (q in j$queries) {
      docs <- q$state$data[["docs", exact = TRUE]]
      if (is.null(docs)) next
      get <- function(f, none) vapply(docs, function(d) f(d) %||% none, none)
      return(data.frame(
        id = get(function(d) as.character(d$id), ""), title = get(function(d) d$heading, ""),
        price = get(function(d) as.numeric(d$price$amount), NA_real_), location = get(function(d) d$location, ""),
        posted = get(function(d) as.numeric(d$timestamp) / 1000, NA_real_), stringsAsFactors = FALSE))
    }
  }
  stop("no listings block found; DBA may have changed its page")
}

# The one ad with this title and price. If several match, the only one from the last 6 hours. Else NULL.
pick_ad <- function(ads, title, price, now) {
  hit <- ads[normalise(ads$title) == normalise(title) & ads$price %in% price & grepl("^\\d+$", ads$id), , drop = FALSE]
  if (nrow(hit) > 1) hit <- hit[!is.na(hit$posted) & hit$posted > now - 6 * 3600, , drop = FALSE]
  if (nrow(hit) == 1) hit else NULL
}

fetch_search <- function(url) {
  resp <- httr2::request(url) |>
    httr2::req_user_agent("dba-deals (personal R script)") |>
    httr2::req_timeout(20) |>
    httr2::req_error(is_error = function(resp) FALSE) |>
    httr2::req_perform()
  list(status = httr2::resp_status(resp), html = httr2::resp_body_string(resp, "UTF-8"))
}

add_links <- function(con, finds, s, now, fetch = fetch_search) {
  if (!isTRUE(s$find_links) || !nrow(finds)) return(finds)
  used <- function(since, what) DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM lookups WHERE at > ? AND refused >= ?", params = list(since, what))$n
  for (i in which(startsWith(finds$id, "n:") & grepl("/search?", finds$url, fixed = TRUE))) {
    if (used(now - 86400, 1) > 0 || used(now - 3600, 0) >= s$links_per_hour) break
    # Not sorted: DBA's robots.txt asks robots to leave sorted searches alone
    url <- sub("&sort=PUBLISHED_DESC", "", finds$url[i], fixed = TRUE)
    Sys.sleep(s$link_pause)
    r <- tryCatch(fetch(url), error = function(e) { message("Link lookup failed: ", conditionMessage(e)); NULL })
    refused <- !is.null(r) && r$status %in% c(401, 403, 429)
    DBI::dbExecute(con, "INSERT INTO lookups VALUES (?,?)", params = list(now, as.integer(refused)))
    if (refused) { message("DBA refused a link lookup (HTTP ", r$status, "). None for the next 24 hours."); break }
    if (is.null(r) || r$status != 200) next
    ad <- tryCatch(pick_ad(parse_search(r$html), finds$title[i], finds$price[i], now),
                   error = function(e) { message("Link lookup: ", conditionMessage(e)); NULL })
    if (is.null(ad)) next
    finds$url[i] <- paste0("https://www.dba.dk/recommerce/forsale/item/", ad$id)
    if (nzchar(ad$location)) finds$location[i] <- ad$location
  }
  finds
}
