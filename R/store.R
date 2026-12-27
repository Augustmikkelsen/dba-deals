# SQLite: price history, handled mails, deals already reported.

open_db <- function(dir) {
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  con <- DBI::dbConnect(RSQLite::SQLite(), file.path(dir, "dba.sqlite"))
  DBI::dbExecute(con, "CREATE TABLE IF NOT EXISTS ads (
    id TEXT, model TEXT, title TEXT, price REAL, qty INTEGER, location TEXT, image TEXT,
    first_seen REAL, last_seen REAL, PRIMARY KEY (id, model))")
  DBI::dbExecute(con, "CREATE TABLE IF NOT EXISTS mails (validity REAL, uid REAL, listings INTEGER,
    trashed INTEGER DEFAULT 0, PRIMARY KEY (validity, uid))")
  DBI::dbExecute(con, "CREATE TABLE IF NOT EXISTS deals (id TEXT PRIMARY KEY, price REAL, at REAL, json TEXT)")
  DBI::dbExecute(con, "CREATE TABLE IF NOT EXISTS looks (id TEXT PRIMARY KEY, price REAL, at REAL, json TEXT)")
  DBI::dbExecute(con, "CREATE TABLE IF NOT EXISTS lookups (at REAL, refused INTEGER)")
  con
}

save_ads <- function(con, ads, now) {
  if (nrow(ads)) DBI::dbExecute(con, "INSERT INTO ads VALUES (?,?,?,?,?,?,?,?,?)
    ON CONFLICT(id, model) DO UPDATE SET title=excluded.title, price=excluded.price, qty=excluded.qty,
      last_seen=excluded.last_seen",
    params = list(ads$id, ads$model, ads$title, ads$price, ads$qty, ads$location, ads$image,
                  rep(now, nrow(ads)), rep(now, nrow(ads))))
  invisible()
}

last_uid <- function(con, v)
  DBI::dbGetQuery(con, "SELECT COALESCE(MAX(uid), 0) AS u FROM mails WHERE validity = ?", params = list(v))$u

save_mail <- function(con, v, uid, n)
  DBI::dbExecute(con, "INSERT OR REPLACE INTO mails (validity, uid, listings) VALUES (?,?,?)", params = list(v, uid, n))

# Drops finds already reported at this price or lower
only_new <- function(con, deals, table = "deals") {
  if (!nrow(deals)) return(deals)
  old <- DBI::dbGetQuery(con, paste("SELECT id, price FROM", table))
  prev <- old$price[match(deals$id, old$id)]
  deals[is.na(prev) | deals$price < prev, , drop = FALSE]
}

save_deals <- function(con, deals, now, table = "deals") {
  for (i in seq_len(nrow(deals)))
    DBI::dbExecute(con, paste("INSERT OR REPLACE INTO", table, "VALUES (?,?,?,?)"),
      params = list(deals$id[i], deals$price[i], now, as.character(jsonlite::toJSON(deals[i, ], digits = NA, na = "null"))))
  invisible(deals)
}

recent_looks <- function(con, since) {
  j <- DBI::dbGetQuery(con, "SELECT json FROM looks WHERE at > ? ORDER BY at DESC", params = list(since))$json
  d <- do.call(rbind, lapply(j, function(x) {
    x <- jsonlite::fromJSON(x)
    if (is.null(x$location)) x$location <- NA_character_
    x[order(names(x))]
  }))
  if (is.null(d)) data.frame() else d
}

recent_deals <- function(con, since) {
  j <- DBI::dbGetQuery(con, "SELECT json FROM deals WHERE at > ?", params = list(since))$json
  d <- do.call(rbind, lapply(j, function(x) {
    x <- jsonlite::fromJSON(x)
    for (f in c("location", "image")) if (is.null(x[[f]])) x[[f]] <- NA_character_
    x[order(names(x))]
  }))
  if (is.null(d)) data.frame() else d[order(-d$est_profit), , drop = FALSE]
}

# TRUE for ads that already came in as a notification in the last two days
already_notified <- function(con, ads, now) {
  seen <- DBI::dbGetQuery(con, "SELECT title, price FROM ads WHERE id LIKE 'n:%' AND last_seen > ?", params = list(now - 2 * 86400))
  if (!nrow(ads)) return(logical())
  j <- DBI::dbGetQuery(con, "SELECT id FROM looks WHERE id LIKE 'n:%' AND at > ?", params = list(now - 2 * 86400))$id
  key <- ad_key(ads$title, ads$price)
  key %in% sub("^n:\\d+:", "", j) | key %in% ad_key(seen$title, seen$price)
}
