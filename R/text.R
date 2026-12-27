# Title handling: normalising, matching models, reading quantities.

normalise <- function(x) {
  x <- tolower(enc2utf8(x))
  x <- gsub("\u00bd", " 1 2", x)
  x <- gsub("\u00e6", "ae", x); x <- gsub("\u00f8", "oe", x); x <- gsub("\u00e5", "aa", x)
  x <- stringi::stri_trans_general(x, "Latin-ASCII")
  x <- gsub("(\\d)[.](\\d{3})\\b", "\\1\\2", x, perl = TRUE)
  trimws(gsub("[^a-z0-9]+", " ", x))
}

has <- function(x, pattern) grepl(pattern, x, perl = TRUE)

# Copies, wanted ads, swaps, posters, broken items, reserved items
REJECT <- paste0(
  "\\b(kopi\\w*|replika\\w*|reproduktion\\w*|inspireret|ligner|plakat\\w*|reklameplakat|",
  "reservedel\\w*|soeges|koebes|byttes|reserveret|solgt|defekt\\w*|reparation\\w*|",
  "miniature\\w*|dukke\\w*|i stil med|uoriginal\\w*|ikke original\\w*)\\b")

# Cushions, covers etc. sold on their own. "stol med hynde" is still a chair.
PART <- "\\b\\w*(hynde|hynder|betraek|skaerm|skaerme|daekken|filtdupper|glidere|dupper)\\b"
WITH_PART <- "\\b(med|inkl|inklusiv|inklusive|samt|og|plus)\\b( \\w+){0,4} \\w*(hynde|hynder|betraek|skaerm|skaerme)\\b"

is_rejected <- function(title) {
  t <- normalise(title)
  plus_part <- grepl("\\+[^+]*(hynde|betr\u00e6k|sk\u00e6rm)", tolower(title))
  part_only <- has(t, PART) & !has(t, WITH_PART) & !plus_part
  # "Hynder til ... og ..." starts with the part, so it is the part
  starts_part <- has(t, "^(\\d+ ?(stk|x)? )?(\\w+ ){0,3}\\w*(hynde|hynder|betraek)\\w* (til|for|passer)\\b")
  has(t, REJECT) | part_only | starts_part
}

WORDS <- c(to = 2, tre = 3, fire = 4, fem = 5, seks = 6, syv = 7, otte = 8, ti = 10)
ITEM <- "(stole|stolene|spisebordsstole|spisestole|laenestole|skalstole|lamper|pendler|pendellamper|bordlamper|sofaer|taburetter|reoler)"

# Number of items in the ad. NA = plural wording but no number given.
quantity <- function(title) {
  t <- normalise(title)
  num <- paste0("(\\d{1,2}|", paste(names(WORDS), collapse = "|"), ")")
  pats <- c(
    paste0("\\b", num, " ?(stk|styk|stykker)\\b"),
    paste0("\\b", num, " x\\b(?! ?\\d)"),
    paste0("\\bx ?", num, "\\b(?! ?(cm|\\d))"),
    paste0("\\bsaet (?:af|med|paa) ", num, "\\b"),
    paste0("^", num, " (?!er\\b)(?:[a-z]+ ){0,3}[a-z]*", ITEM, "\\b"))
  one <- function(s) {
    for (p in pats) {
      m <- regmatches(s, regexec(p, s, perl = TRUE))[[1]]
      if (length(m) > 1) {
        n <- if (m[2] %in% names(WORDS)) WORDS[[m[2]]] else as.integer(m[2])
        if (n >= 1 && n <= 20) return(as.integer(n))
      }
    }
    if (has(s, paste0("\\b[a-z]*", ITEM, "\\b"))) NA_integer_ else 1L
  }
  vapply(t, one, integer(1), USE.NAMES = FALSE)
}

matches_model <- function(title, include, exclude) {
  t <- normalise(title)
  ok <- has(t, include)
  if (!is.na(exclude) && nzchar(exclude)) ok <- ok & !has(t, exclude)
  ok & !is_rejected(title)
}
