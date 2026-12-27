esc <- function(x) {
  x <- as.character(x); x[is.na(x)] <- ""
  for (p in list(c("&", "&amp;"), c("<", "&lt;"), c(">", "&gt;"), c("\"", "&quot;"), c("'", "&#39;")))
    x <- gsub(p[1], p[2], x, fixed = TRUE)
  x
}
kr <- function(x) paste(format(round(x), big.mark = ".", decimal.mark = ",", trim = TRUE, scientific = FALSE), "kr.")

write_report <- function(deals, looks, s, now) {
  utils::write.csv(deals, file.path(s$data_dir, "deals.csv"), row.names = FALSE, fileEncoding = "UTF-8")
  img <- if (!nrow(deals)) "" else ifelse(grepl("^https://images\\.dbastatic\\.dk/", deals$image),
                paste0("<img loading='lazy' alt='' src='", esc(deals$image), "'>"), "")
  rows <- if (nrow(deals)) paste0(
    "<tr><td>", img, "</td><td><a href='", esc(deals$url), "'>", esc(deals$title), "</a><br><small>",
    esc(deals$model), " \u00b7 ", esc(deals$location), "</small></td><td>", kr(deals$price),
    ifelse(deals$qty > 1, paste0("<br><small>", deals$qty, " pcs, ", kr(deals$unit_price), " each</small>"), ""),
    "</td><td>", kr(deals$median_price), "<br><small>", deals$comps, " ads</small></td><td><b>",
    kr(deals$est_profit), "</b></td><td>", esc(deals$notes), "</td></tr>", collapse = "\n")
    else "<tr><td colspan='6'>No deals yet.</td></tr>"
  html <- paste0("<!doctype html><html lang='en'><meta charset='utf-8'>",
    "<meta name='viewport' content='width=device-width'><title>DBA deals</title><style>",
    "body{font:15px system-ui;margin:24px;color:#222}table{border-collapse:collapse;width:100%}",
    "td,th{padding:10px;border-bottom:1px solid #ddd;text-align:left;vertical-align:top}",
    "img{width:110px;height:110px;object-fit:cover}small{color:#666}</style><h1>DBA deals</h1><p>",
    format(as.POSIXct(now, origin = "1970-01-01", tz = "Europe/Copenhagen"), "%d-%m-%Y %H:%M"),
    "</p><table><tr><th></th><th>Ad</th><th>Price</th><th>Median asking price</th><th>Est. profit</th><th>Check</th></tr>",
    rows, "</table><h2>Worth a look</h2><p>No price verdict, but the title names a known maker or model.</p><table>",
    "<tr><th>Ad</th><th>Price</th><th>Why</th></tr>",
    if (nrow(looks)) paste0("<tr><td><a href='", esc(looks$url), "'>", esc(looks$title), "</a></td><td>", kr(looks$price),
                            "</td><td>", esc(looks$why), "</td></tr>", collapse = "\n")
    else "<tr><td colspan='3'>Nothing yet.</td></tr>",
    "</table></html>")
  writeLines(enc2utf8(html), file.path(s$data_dir, "deals.html"), useBytes = TRUE)
}

push <- function(deals, looks, s) {
  if (!nzchar(s$ntfy_topic) || !(nrow(deals) + nrow(looks))) return(invisible())
  top <- utils::head(deals, 5)
  look <- utils::head(looks, 5)
  body <- paste(c(
    if (nrow(top)) paste0("DEAL ", top$title, ": ", kr(top$price), ", est. profit ", kr(top$est_profit), "\n", top$url),
    if (nrow(look)) paste0("Look: ", look$title, ": ", kr(look$price), " (", look$why, ")\n", look$url)), collapse = "\n\n")
  tryCatch(httr2::request("https://ntfy.sh") |> httr2::req_url_path_append(s$ntfy_topic) |>
             httr2::req_body_raw(enc2utf8(body), "text/plain; charset=utf-8") |> httr2::req_perform(),
           error = function(e) message("Push failed: ", conditionMessage(e)))
  invisible()
}
