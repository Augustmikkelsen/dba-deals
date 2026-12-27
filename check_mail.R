# See what the script reads out of one saved alert: Rscript check_mail.R alert.eml
options(dba.testing = TRUE); source("run.R", encoding = "UTF-8")
f <- commandArgs(TRUE)[1]
a <- parse_alert(readBin(f, "raw", file.size(f)))
if (!nrow(a)) cat("No listings recognised in this mail.\n") else {
  m <- read_models()
  a$model <- vapply(a$title, function(t) paste(m$model[mapply(function(i, e) matches_model(t, i, e), m$include, m$exclude)], collapse = ", "), "")
  a$qty <- quantity(a$title); print(a[, c("id", "title", "price", "qty", "model")], row.names = FALSE)
}
