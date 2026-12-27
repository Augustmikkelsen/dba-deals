# Makes a separate key for the iPhone that can add notifications but not read or delete them.
# Rscript phone_token.R
options(dba.testing = TRUE); source("run.R", encoding = "UTF-8")
s <- settings
pw <- upstash(s, list("ACL", "GENTOKEN"))
upstash(s, list("ACL", "SETUSER", "iphone", "reset", "on", paste0(">", pw), paste0("~", s$queue), "+rpush"))
token <- upstash(s, list("ACL", "RESTTOKEN", "iphone", pw))
can_read <- tryCatch({ upstash(s, list("LRANGE", s$queue, "0", "0"), token); TRUE }, error = function(e) FALSE)
if (can_read) stop("The new key can read the queue, which it should not. Do not use it.")
cat("Key for the iPhone:\n", token, "\n", sep = "")
