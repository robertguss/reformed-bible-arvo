## Reformed confession & catechism article identifier parser and formatter matching v1 semantics.
module Domain.Confessions
expose ConfessionMeta(..),
ArticleIdentifier(..),
InvalidArticleError(..),
all_confession_ids,
abbreviation_of,
meta_of,
parse_article_identifier,
format_article_identifier

## Numbering grammar metadata for one Reformed standard.
struct ConfessionMeta
  id: Text
  abbreviation: Text
  numbering: Text
  names: List(Text)
end

## Canonical parsed `(confession, article)` identifier.
struct ArticleIdentifier
  confession: Text
  article: Text
end

## Typed failure when parsing a confession article identifier.
struct InvalidArticleError
  input: Text
  reason: Text
end

fn catalog_forms() : List(ConfessionMeta)
  [
    ConfessionMeta(
      id: "wcf",
      abbreviation: "WCF",
      numbering: "section",
      names: ["westminster confession", "westminster confession of faith"]
    ),
    ConfessionMeta(
      id: "wlc",
      abbreviation: "WLC",
      numbering: "question",
      names: ["westminster larger catechism", "larger catechism"]
    ),
    ConfessionMeta(
      id: "wsc",
      abbreviation: "WSC",
      numbering: "question",
      names: ["westminster shorter catechism", "shorter catechism"]
    ),
    ConfessionMeta(
      id: "hc",
      abbreviation: "HC",
      numbering: "lords-day-question",
      names: ["heidelberg catechism", "heidelberg"]
    ),
    ConfessionMeta(
      id: "bc",
      abbreviation: "BC",
      numbering: "article",
      names: ["belgic confession", "belgic"]
    ),
    ConfessionMeta(
      id: "cd",
      abbreviation: "CD",
      numbering: "head",
      names: ["canons of dort", "canons of dordt"]
    )
  ]
end

## Canonical ordered list of the six confession IDs.
fn all_confession_ids() : List(Text)
  ["wcf", "wlc", "wsc", "hc", "bc", "cd"]
end

## Looks up numbering metadata for a confession ID.
fn meta_of(id: Text) : Option(ConfessionMeta)
  clean = id.trim.ascii_lowercase
  for m in catalog_forms()
    return Some(m) if m.id == clean
  end
  None
end

## Returns standard abbreviation (`WCF`, `WLC`, `WSC`, `HC`, `BC`, `CD`) for a confession ID.
fn abbreviation_of(id: Text) : Text
  case meta_of(id)
    Some(m): m.abbreviation
    None: id.trim.ascii_uppercase
  end
end

fn lords_day_first_questions() : List(Int)
  [
    1, 3, 6, 9, 12, 16, 20, 24, 26, 27, 29, 31, 33, 35, 37, 40, 45, 46, 50, 53, 54, 57, 59, 62, 65,
    69, 72, 75, 78, 80, 83, 86, 88, 92, 96, 99, 101, 103, 104, 105, 108, 110, 112, 113, 116, 120,
    122, 123, 124, 125, 126, 127
  ]
end

fn ascii_digits?(s: Text) : Bool
  return false if s.empty?
  for b in s.bytes.to_list
    c = b.to_int
    return false if c < 48 or c > 57
  end
  true
end

fn positive_int(raw: Text) : Option(Int)
  clean = raw.trim
  return None if not ascii_digits?(clean)
  case clean.to_int
    Some(n) if n >= 1: Some(n)
    Some(_) | None: None
  end
end

fn collapse_spaces(raw: Text) : Text
  var parts = []
  var cur = []
  for ch in raw.trim.chars
    if ch.ascii_white_space?
      if not cur.empty?
        parts = parts.append(Text.from_chars(cur))
        cur = []
      end
    else
      cur = cur.append(ch)
    end
  end
  if not cur.empty?
    parts = parts.append(Text.from_chars(cur))
  end
  parts.join(" ")
end

fn named_aliases_longest_first() : List((Text, Text))
  var pairs = []
  for m in catalog_forms()
    pairs = pairs.append((m.abbreviation.ascii_lowercase, m.id))
    for nm in m.names
      pairs = pairs.append((nm, m.id))
    end
  end
  pairs.sort_by_desc(fn(p) p.0.bytes.size end)
end

fn strip_prefix_ci(text: Text, prefixes: List(Text)) : Text
  for p in prefixes
    if text.starts_with?(p)
      return (text.drop_prefix(p) or text).trim
    end
  end
  text.trim
end

fn parse_question_number(rest: Text) : Option(Int)
  clean = strip_prefix_ci(rest, ["question.", "question", "q.", "q"])
  positive_int(clean)
end

fn parse_article_number(rest: Text) : Option(Int)
  clean = strip_prefix_ci(rest, ["article.", "article", "art.", "art"])
  positive_int(clean)
end

fn parse_lords_day_number(rest: Text) : Option(Int)
  for pref in [
    "lord's day.",
    "lord's day",
    "lord’s day.",
    "lord’s day",
    "lords day.",
    "lords day",
    "ld.",
    "ld"
  ]
    if rest.starts_with?(pref)
      tail = (rest.drop_prefix(pref) or "").trim
      return positive_int(tail)
    end
  end
  None
end

fn roman_or_arabic_num(part: Text) : Option(Text)
  p = part.trim
  if p == "i" or p == "1"
    Some("1")
  else if p == "ii" or p == "2"
    Some("2")
  else if p == "iii" or p == "3"
    Some("3")
  else if p == "iv" or p == "4"
    Some("4")
  else if p == "v" or p == "5"
    Some("5")
  else
    None
  end
end

fn head_of(typed: Text) : Option(Text)
  norm = typed.trim.replace("-", "/")
  parts = norm.split("/")
  if parts.size == 1
    case roman_or_arabic_num(parts.get(0) or "")
      Some("1"): Some("I")
      Some("2"): Some("II")
      Some("3"): Some("III-IV")
      Some("4"): Some("III-IV")
      Some("5"): Some("V")
      Some(_) | None: None
    end
  else if parts.size == 2
    a = roman_or_arabic_num(parts.get(0) or "")
    b = roman_or_arabic_num(parts.get(1) or "")
    if a == Some("3") and b == Some("4"): Some("III-IV") else: None
  else
    None
  end
end

fn split_head_article(raw: Text) : Result((Text, Text), Text)
  ## Normalize `III/IV.4`, `iii-iv 4`, `1 . 7`, `v:2` -> head token + article number.
  clean = raw.replace(":", ".").trim
  if clean.contains?(".")
    parts = clean.split(".")
    return Error("malformed") if parts.size != 2
    h_raw = (parts.get(0) or "").replace(" ", "").trim
    a_raw = (parts.get(1) or "").trim
    return Ok((h_raw, a_raw))
  end
  toks = collapse_spaces(clean).split(" ")
  if toks.size < 2
    return Error("missing_section") if head_of(clean) != None
    return Error("malformed")
  end
  art = toks.last or ""
  h_raw = toks.take(toks.size - 1).join("")
  Ok((h_raw, art))
end

fn parse_article_of(numbering: Text, rest: Text) : Result(Text, Text)
  if numbering == "section"
    norm = rest.replace(":", ".").trim
    return Error("missing_section") if ascii_digits?(norm)
    parts = norm.split(".")
    return Error("malformed") if parts.size != 2
    ch = try positive_int(parts.get(0) or "").or_fail("malformed")
    sec = try positive_int(parts.get(1) or "").or_fail("malformed")
    Ok("#{ch}.#{sec}")
  else if numbering == "question"
    n = try parse_question_number(rest).or_fail("malformed")
    Ok("Q#{n}")
  else if numbering == "lords-day-question"
    case parse_lords_day_number(rest)
      Some(ld):
        q = try lords_day_first_questions().get(ld - 1).or_fail("malformed")
        Ok("Q#{q}")
      None:
        n = try parse_question_number(rest).or_fail("malformed")
        Ok("Q#{n}")
    end
  else if numbering == "article"
    n = try parse_article_number(rest).or_fail("malformed")
    Ok("Art#{n}")
  else
    return Ok("Conclusion") if rest == "conclusion"
    (h_raw, a_raw) = try split_head_article(rest)
    hd = try head_of(h_raw).or_fail("malformed")
    art = try positive_int(a_raw).or_fail("malformed")
    Ok("#{hd}.#{art}")
  end
end

## Parses a free-form confession citation (`"WCF 3.5"`, `"HC LD 32"`, `"BC Art. 16"`, `"CD III/IV 4"`).
fn parse_article_identifier(input: Text) : Result(ArticleIdentifier, InvalidArticleError)
  text = collapse_spaces(input).ascii_lowercase
  var found = None
  for (name, cid) in named_aliases_longest_first()
    if text == name or text.starts_with?("#{name} ")
      found = Some((name, cid))
      break
    end
  end
  (matched_name, cid) = try found.or_fail(
    InvalidArticleError(input: input, reason: "unknown_confession")
  )
  tail = (text.drop_prefix(matched_name) or "").trim
  numbering = case meta_of(cid)
    Some(m): m.numbering
    None: return Error(InvalidArticleError(input: input, reason: "unknown_confession"))
  end
  case parse_article_of(numbering, tail)
    Ok(art): Ok(ArticleIdentifier(confession: cid, article: art))
    Error(r): Error(InvalidArticleError(input: input, reason: r))
  end
end

## Formats a `(confession, article)` pair in standard reader style (`"WCF 3.5"`, `"BC Art. 16"`).
fn format_article_identifier(confession: Text, article: Text) : Text
  abbr = abbreviation_of(confession)
  if article.starts_with?("Art")
    num = article.drop_prefix("Art") or article
    "#{abbr} Art. #{num}"
  else
    "#{abbr} #{article}"
  end
end

test "confession identifier parser and formatter match all v1 Reformed standards and edge forms"
  assert parse_article_identifier("WCF 3.5") ==
    Ok(ArticleIdentifier(confession: "wcf", article: "3.5"))
  assert parse_article_identifier("Westminster Confession 3:6") ==
    Ok(ArticleIdentifier(confession: "wcf", article: "3.6"))
  assert parse_article_identifier("wcf 3") ==
    Error(InvalidArticleError(input: "wcf 3", reason: "missing_section"))
  assert parse_article_identifier("WLC Q45") ==
    Ok(ArticleIdentifier(confession: "wlc", article: "Q45"))
  assert parse_article_identifier("WSC 30") ==
    Ok(ArticleIdentifier(confession: "wsc", article: "Q30"))
  assert parse_article_identifier("hc Q1") ==
    Ok(ArticleIdentifier(confession: "hc", article: "Q1"))
  assert parse_article_identifier("HC LD 32") ==
    Ok(ArticleIdentifier(confession: "hc", article: "Q86"))
  assert parse_article_identifier("BC Art. 16") ==
    Ok(ArticleIdentifier(confession: "bc", article: "Art16"))
  assert parse_article_identifier("CD III/IV 4") ==
    Ok(ArticleIdentifier(confession: "cd", article: "III-IV.4"))
  assert parse_article_identifier("cd Conclusion") ==
    Ok(ArticleIdentifier(confession: "cd", article: "Conclusion"))
  assert parse_article_identifier("lbc 3.1") ==
    Error(InvalidArticleError(input: "lbc 3.1", reason: "unknown_confession"))
  assert format_article_identifier("bc", "Art16") == "BC Art. 16"
  assert format_article_identifier("wcf", "3.6") == "WCF 3.6"
  assert format_article_identifier("hc", "Q1") == "HC Q1"
end
