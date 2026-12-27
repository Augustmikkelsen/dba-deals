# Sends one example alert to your phone: Rscript test_alert.R "Trip trap højstol" 200
# Tapping it should open DBA with that ad at or near the top. Use a title and price you just saw.
options(dba.testing = TRUE); source("run.R", encoding = "UTF-8")
if (!nzchar(settings$ntfy_topic)) stop("Set DBA_NTFY_TOPIC in the .Renviron file first.")
a <- commandArgs(TRUE); if (length(a) < 2) a <- c("Trip trap h\u00f8jstol", "200")
ad <- data.frame(id = "n:test", title = enc2utf8(a[1]), price = as.numeric(a[2]), link = NA_character_)
con <- open_db(settings$data_dir)
find <- add_links(con, data.frame(id = ad$id, title = ad$title, price = ad$price, location = NA_character_, url = ad_url(ad)),
                  settings, as.numeric(Sys.time()))      # makes one DBA search, if find_links is on
DBI::dbDisconnect(con)
push(data.frame(), data.frame(title = ad$title, price = ad$price, location = NA_character_, why = "Test alert", url = find$url), settings)
cat("Sent. The link is:\n", find$url, "\n", sep = "")
