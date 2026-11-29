## Pure-Mo Robinson Greek and OSHM/STEPBible Hebrew morphology code decoder.
module Domain.Morphology
expose MorphDecoded(..),
decode_morphology

## Structured human-readable morphology breakdown.
struct MorphDecoded
  code: Text
  language: Text
  summary: Text
  parts: List(Text)
end

fn decode_case(ch: Text) : Option(Text)
  case ch
    "N": Some("nominative")
    "G": Some("genitive")
    "D": Some("dative")
    "A": Some("accusative")
    "V": Some("vocative")
    _: None
  end
end

fn decode_number(ch: Text) : Option(Text)
  case ch
    "S": Some("singular")
    "P": Some("plural")
    _: None
  end
end

fn decode_gender(ch: Text) : Option(Text)
  case ch
    "M": Some("masculine")
    "F": Some("feminine")
    "N": Some("neuter")
    _: None
  end
end

fn decode_person_grc(ch: Text) : Option(Text)
  case ch
    "1": Some("1st person")
    "2": Some("2nd person")
    "3": Some("3rd person")
    _: None
  end
end

fn decode_tense(ch: Text) : Text
  case ch
    "P": "present"
    "I": "imperfect"
    "F": "future"
    "A": "aorist"
    "R": "perfect"
    "L": "pluperfect"
    "X": "no tense stated"
    _: ch
  end
end

fn decode_voice(ch: Text) : Text
  case ch
    "A": "active"
    "M": "middle"
    "P": "passive"
    "E": "middle or passive"
    "D": "middle deponent"
    "O": "passive deponent"
    "N": "middle or passive deponent"
    "Q": "impersonal active"
    "X": "no voice stated"
    _: ch
  end
end

fn decode_mood(ch: Text) : Text
  case ch
    "I": "indicative"
    "S": "subjunctive"
    "O": "optative"
    "M": "imperative"
    "N": "infinitive"
    "P": "participle"
    "R": "imperative participle"
    _: ch
  end
end

fn decode_grc_suffix(suf: Text) : Text
  case suf
    "C": "comparative"
    "S": "superlative"
    "N": "negative"
    "K": "crasis"
    "ATT": "Attic"
    "ABB": "abbreviated"
    "I": "interrogative"
    "L": "location"
    "P": "personal"
    "T": "transliterated"
    "G": "proper name"
    _: suf
  end
end

fn char_at_text(s: Text, idx: Int) : Text
  case s.chars.get(idx)
    Some(c): c.to_text
    None: ""
  end
end

fn decode_cng(spec: Text) : List(Text)
  var out = []
  var i = 0
  chars = spec.chars
  while i < chars.size
    tok = (chars.get(i) or ' ').to_text
    if i == 0 and (tok == "1" or tok == "2" or tok == "3")
      if decode_person_grc(tok) is Some(p)
        out = out.append(p)
      end
    else if decode_case(tok) is Some(cs)
      out = out.append(cs)
    else if decode_number(tok) is Some(nm)
      out = out.append(nm)
    else if decode_gender(tok) is Some(gn)
      out = out.append(gn)
    end
    i += 1
  end
  out
end

fn decode_greek(code: Text) : MorphDecoded
  parts = code.trim.ascii_uppercase.split("-")
  pos = parts.get(0) or ""
  var out = []
  if pos == "V"
    out = out.append("verb")
    tvm = parts.get(1) or ""
    if tvm.chars.size >= 3
      out = out.append(decode_tense(char_at_text(tvm, 0)))
      out = out.append(decode_voice(char_at_text(tvm, 1)))
      out = out.append(decode_mood(char_at_text(tvm, 2)))
    else if tvm.chars.size >= 2
      out = out.append(decode_voice(char_at_text(tvm, 0)))
      out = out.append(decode_mood(char_at_text(tvm, 1)))
    end
    rest = parts.get(2) or ""
    if not rest.empty?
      out = out.concat(decode_cng(rest))
    end
    var i = 3
    while i < parts.size
      suf = parts.get(i) or ""
      if not suf.empty?
        out = out.append(decode_grc_suffix(suf))
      end
      i += 1
    end
  else if pos == "N" or pos == "A" or pos == "T" or pos == "P" or pos == "R" or pos == "D" or
    pos == "K" or
    pos == "I" or
    pos == "X" or
    pos == "Q" or
    pos == "F" or
    pos == "S" or
    pos == "C"
    pos_name = case pos
      "N": "noun"
      "A": "adjective"
      "T": "definite article"
      "P": "personal pronoun"
      "R": "relative pronoun"
      "D": "demonstrative pronoun"
      "K": "correlative pronoun"
      "I": "interrogative pronoun"
      "X": "indefinite pronoun"
      "Q": "correlative/interrogative pronoun"
      "F": "reflexive pronoun"
      "S": "possessive pronoun"
      _: "reciprocal pronoun"
    end
    out = out.append(pos_name)
    for seg in parts.drop(1)
      if seg == "OI" or seg == "LI" or seg == "NUI" or seg == "PRI" or seg == "NLI"
        out = out.append("indeclinable")
      else
        decoded_cng = decode_cng(seg)
        if not decoded_cng.empty?
          out = out.concat(decoded_cng)
        else if not seg.empty?
          out = out.append(decode_grc_suffix(seg))
        end
      end
    end
  else if pos == "CONJ"
    out = out.append("conjunction")
  else if pos == "PREP"
    out = out.append("preposition")
  else if pos == "ADV"
    out = out.append("adverb")
  else if pos == "PRT"
    out = out.append("particle")
  else if pos == "INJ"
    out = out.append("interjection")
  else if pos == "COND"
    out = out.append("conditional particle")
  else if pos == "HEB"
    out = out.append("Hebrew transliterated word")
  else if pos == "ARAM"
    out = out.append("Aramaic transliterated word")
  else if pos.empty?
    out = out.append("unparsed")
  else
    out = out.append(pos.ascii_lowercase)
  end
  for seg in parts.drop(1)
    if (pos == "CONJ" or pos == "PREP" or pos == "ADV" or pos == "PRT" or pos == "INJ" or
      pos == "COND") and not seg.empty?
      out = out.append(decode_grc_suffix(seg))
    end
  end
  MorphDecoded(code: code, language: "grc", summary: out.join(" "), parts: out)
end

fn heb_stem(ch: Text, aram?: Bool) : Text
  if aram?
    case ch
      "p": "Peal"
      "P": "Peil"
      "u": "Hophal"
      "i": "Ithpeel"
      "t": "Ithpaal"
      "e": "Hithpeel"
      "A": "Aphel"
      "h": "Haphel"
      "s": "Shaphel"
      "H": "Hophal"
      "q": "Pael"
      "o": "Polel"
      _: "stem '#{ch}'"
    end
  else
    case ch
      "q": "Qal"
      "N": "Niphal"
      "p": "Piel"
      "P": "Pual"
      "h": "Hiphil"
      "H": "Hophal"
      "t": "Hithpael"
      "o": "Polel"
      "O": "Polal"
      "r": "Hithpolel"
      "m": "Poel"
      "M": "Poal"
      "k": "Palel"
      "K": "Pulal"
      "Q": "Qal passive"
      "l": "Pilpel"
      "L": "Polpal"
      "f": "Hithpalpel"
      "D": "Nithpael"
      "j": "Pealal"
      "i": "Pilel"
      "u": "Hothpaal"
      "c": "Tiphil"
      "v": "Hishtaphel"
      "w": "Nithpalel"
      "y": "Nithpoel"
      "z": "Hithpoel"
      _: "stem '#{ch}'"
    end
  end
end

fn heb_conj(ch: Text) : Text
  case ch
    "p": "perfect"
    "q": "sequential perfect"
    "i": "imperfect"
    "w": "wayyiqtol"
    "h": "cohortative"
    "j": "jussive"
    "v": "imperative"
    "r": "active participle"
    "s": "passive participle"
    "a": "infinitive absolute"
    "c": "infinitive construct"
    _: ch
  end
end

fn heb_gender(ch: Text) : Text
  case ch
    "m": "masculine"
    "f": "feminine"
    "b" | "c": "common"
    _: ch
  end
end

fn heb_number(ch: Text) : Text
  case ch
    "s": "singular"
    "p": "plural"
    "d": "dual"
    _: ch
  end
end

fn heb_state(ch: Text) : Text
  case ch
    "a": "absolute"
    "c": "construct"
    "d": "determined"
    _: ch
  end
end

fn decode_hebrew_segment(seg: Text, aram?: Bool) : Text
  chars = seg.chars
  return seg if chars.empty?
  body = if chars.get(0) == Some('H') or chars.get(0) == Some('A')
    Text.from_chars(chars.drop(1))
  else
    seg
  end
  b = body.chars
  return seg if b.empty?
  p0 = (b.get(0) or ' ').to_text
  if p0 == "C"
    return "conjunction"
  else if p0 == "D"
    return "adverb"
  else if p0 == "T"
    case char_at_text(body, 1)
      "d": return "definite article"
      "r": return "relative particle"
      "o": return "direct object marker"
      "i": return "interrogative particle"
      "m": return "demonstrative particle"
      _: return "particle"
    end
  else if p0 == "R"
    if char_at_text(body, 1) == "d": "preposition with definite article" else: "preposition"
  else if p0 == "S"
    prefix = case char_at_text(body, 1)
      "p": "pronominal suffix"
      "d": "directional he"
      "h": "paragogic he"
      "n": "paragogic nun"
      _: "suffix"
    end
    var details = [prefix]
    if b.size >= 5
      details = details.append("#{char_at_text(body, 2)}p")
        .append(heb_gender(char_at_text(body, 3)))
        .append(heb_number(char_at_text(body, 4)))
    end
    details.join(" ")
  else if p0 == "N" or p0 == "A" or p0 == "P"
    head = if p0 == "N"
      "noun"
    else if p0 == "A"
      "adjective"
    else
      "pronoun"
    end
    var out = [head]
    if p0 == "N" and char_at_text(body, 1) == "p"
      out = out.append("proper")
    else
      if b.size >= 3
        out = out.append(heb_gender(char_at_text(body, 2)))
      end
      if b.size >= 4
        out = out.append(heb_number(char_at_text(body, 3)))
      end
      if b.size >= 5
        out = out.append(heb_state(char_at_text(body, 4)))
      end
    end
    out.join(" ")
  else if p0 == "V"
    var out = ["verb"]
    if b.size >= 2
      out = out.append(heb_stem(char_at_text(body, 1), aram?))
    end
    if b.size >= 3
      out = out.append(heb_conj(char_at_text(body, 2)))
    end
    if b.size >= 6
      out = out.append("#{char_at_text(body, 3)}p")
        .append(heb_gender(char_at_text(body, 4)))
        .append(heb_number(char_at_text(body, 5)))
    else if b.size >= 5
      out = out.append(heb_gender(char_at_text(body, 3)))
        .append(heb_number(char_at_text(body, 4)))
    end
    out.join(" ")
  else
    body
  end
end

fn decode_hebrew(code: Text) : MorphDecoded
  trimmed = code.trim
  aram? = trimmed.starts_with?("A")
  segs = trimmed.split("/")
  decoded_segs = segs.map(fn(s) decode_hebrew_segment(s, aram?) end)
  lang = if aram?: "arc" else: "hbo"
  MorphDecoded(
    code: code,
    language: lang,
    summary: decoded_segs.join(" + "),
    parts: decoded_segs
  )
end

## Decodes a Robinson Greek or OSHM Hebrew/Aramaic morphology code into human-readable parts.
fn decode_morphology(code: Text, lang_hint: Option(Text)) : MorphDecoded
  clean = code.trim
  if clean.empty?
    return MorphDecoded(code: code, language: lang_hint or "unknown", summary: "unparsed", parts: [])
  end
  is_heb? = case lang_hint
    Some("hbo"): true
    Some("arc"): true
    Some("grc"): false
    Some(_) | None:
      clean.starts_with?("H") or (clean.starts_with?("A") and not clean.starts_with?("ADV") and
        not clean.starts_with?("ARAM") and
        not clean.starts_with?("A-"))
  end
  if is_heb?: decode_hebrew(clean) else: decode_greek(clean)
end

test "decodes Robinson Greek and OSHM compound Hebrew morphology cleanly"
  g1 = decode_morphology("V-RAI-1P", Some("grc"))
  assert g1.language == "grc"
  assert g1.summary == "verb perfect active indicative 1st person plural"

  g2 = decode_morphology("N-NSM", None)
  assert g2.summary == "noun nominative singular masculine"

  g3 = decode_morphology("A-APM-C", Some("grc"))
  assert g3.summary == "adjective accusative plural masculine comparative"

  h1 = decode_morphology("HC/Ncbda", Some("hbo"))
  assert h1.language == "hbo"
  assert h1.summary.contains?("conjunction")

  h2 = decode_morphology("HAampc/Sp3ms", None)
  assert h2.summary == "adjective masculine plural construct + pronominal suffix 3p masculine singular"
end
