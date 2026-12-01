## Complete deterministic in-memory MoDB corpus fixture mirroring the real 17-bucket + FTS v2 schema
## for parity, SecurityMatrix, and deterministic eval unit tests (`Files.in_memory({})`).
module Tests.CorpusFixture
expose seed_fixture,
default_test_env_map
use Json
use Modb
use Modb.Fts

fn jkv(bucket: Text, key: Text, doc: Json) : (Text, Bytes, Bytes)
  (bucket, key.bytes, doc.to_text.bytes)
end

fn make_catalog_resource(
  id: Text,
  kind: Text,
  title: Text,
  creator: Text,
  edition: Text,
  lang: Text,
  spdx: Text,
  license_url: Text,
  attr_text: Text,
  source_url: Text,
  available?: Bool,
  ingested: List((Text, List(Int))),
  scope_opt: Option(List(Text))
) : Json
  ing_arr = ingested.map(fn(pair)
    Json.Object({
      "book": Json.String(pair.0),
      "chapters": Json.Array(pair.1.map(fn(c) Json.int(c) end))
    })
  end)
  var m = {
    "id": Json.String(id),
    "kind": Json.String(kind),
    "title": Json.String(title),
    "name": Json.String(title),
    "creator": Json.String(creator),
    "edition": Json.String(edition),
    "language": Json.String(lang),
    "license": Json.Object({"spdx": Json.String(spdx), "url": Json.String(license_url)}),
    "attribution": Json.Object({"text": Json.String(attr_text)}),
    "sourceUrl": Json.String(source_url),
    "surfaces": Json.Array([Json.String("web"), Json.String("api"), Json.String("mcp")]),
    "status": Json.Object({"state": Json.String("active")}),
    "available": Json.Boolean(available?),
    "ingested": Json.Array(ing_arr)
  }
  if scope_opt is Some(sc)
    m = m.set("scope", Json.Array(sc.map(fn(s) Json.String(s) end)))
  end
  Json.Object(m)
end

## Seeds `dist/corpus.modb` inside `files` with all 17 buckets + `__fts:corpus` and returns `"dist/corpus.modb"`.
fn seed_fixture(files: Files) : Text
  if not files.read_only.exists?("dist")
    case files.make_folder("dist")
      Ok(_): Unit
      Error(_): stop "make dist folder"
    end
  end
  path = "dist/corpus.modb"
  store0 = case Modb.open(files, path)
    Ok(s): s
    Error(_): stop "open fixture modb"
  end

  catalog_list = [
    make_catalog_resource(
      "bsb",
      "translation",
      "Berean Standard Bible",
      "Berean Bible Translation Committee",
      "BSB 2023",
      "en",
      "LicenseRef-BSB-Dedication",
      "https://berean.bible/terms.htm",
      "The Holy Bible, Berean Standard Bible (BSB), public domain.",
      "https://berean.bible",
      true,
      [("Rom", [8, 16]), ("Matt", [13]), ("Mark", [4]), ("Ps", [23, 119]), ("Gen", [1])],
      None
    ),
    make_catalog_resource(
      "kjv",
      "translation",
      "King James Version",
      "Church of England",
      "KJV 1769",
      "en",
      "CC0-1.0",
      "https://spdx.org/licenses/CC0-1.0.html",
      "King James Version (Public Domain).",
      "https://openbible.info",
      true,
      [("Rom", [8, 16])],
      None
    ),
    make_catalog_resource(
      "calvin-commentaries",
      "commentary",
      "Calvin's Commentaries",
      "John Calvin",
      "CTS 1844-1856",
      "en",
      "CC0-1.0",
      "https://spdx.org/licenses/CC0-1.0.html",
      "John Calvin, Commentaries on the Bible (CTS, Public Domain).",
      "https://ccel.org/ccel/calvin",
      true,
      [("Rom", [8]), ("Matt", [13]), ("Mark", [4])],
      None
    ),
    make_catalog_resource(
      "dickson",
      "commentary",
      "David Dickson on Romans",
      "David Dickson",
      "1654",
      "en",
      "CC0-1.0",
      "https://spdx.org/licenses/CC0-1.0.html",
      "David Dickson, Exposition of the Epistles (Public Domain).",
      "https://ccel.org/ccel/dickson",
      true,
      [("Rom", [8])],
      Some(["Rom"])
    ),
    make_catalog_resource(
      "hc",
      "confession",
      "Heidelberg Catechism",
      "Zacharias Ursinus & Caspar Olevianus",
      "1563",
      "en",
      "CC0-1.0",
      "https://spdx.org/licenses/CC0-1.0.html",
      "Heidelberg Catechism (1563), Public Domain.",
      "https://reformed.example/hc",
      true,
      [],
      None
    ),
    make_catalog_resource(
      "wcf",
      "confession",
      "Westminster Confession of Faith",
      "Westminster Assembly",
      "1646",
      "en",
      "CC0-1.0",
      "https://spdx.org/licenses/CC0-1.0.html",
      "Westminster Confession of Faith (1646), Public Domain.",
      "https://reformed.example/wcf",
      true,
      [],
      None
    ),
    make_catalog_resource(
      "openbible-xrefs",
      "cross-references",
      "Treasury of Scripture Knowledge / OpenBible Cross-References",
      "OpenBible.info",
      "2024",
      "en",
      "CC-BY-4.0",
      "https://spdx.org/licenses/CC-BY-4.0.html",
      "Cross-references from OpenBible.info, CC-BY-4.0.",
      "https://www.openbible.info/labs/cross-references/",
      true,
      [("Rom", [8])],
      None
    ),
    make_catalog_resource(
      "sblgnt",
      "original-language",
      "SBL Greek New Testament with STEPBible TAGNT",
      "SBL / STEPBible",
      "SBLGNT 2010",
      "grc",
      "CC-BY-4.0",
      "https://spdx.org/licenses/CC-BY-4.0.html",
      "SBL Greek New Testament (CC-BY-4.0) with STEPBible TAGNT morphology.",
      "https://sblgnt.com",
      true,
      [("Rom", [8])],
      None
    ),
    make_catalog_resource(
      "stepbible-tahot",
      "original-language",
      "STEPBible TAHOT Hebrew Old Testament",
      "STEPBible / Tyndale House",
      "TAHOT 2024",
      "hbo",
      "CC-BY-4.0",
      "https://spdx.org/licenses/CC-BY-4.0.html",
      "Translators Amalgamated Hebrew OT, Tyndale House (CC-BY-4.0).",
      "https://github.com/STEPBible/STEPBible-Data",
      true,
      [("Gen", [1]), ("Ps", [23])],
      None
    ),
    make_catalog_resource(
      "stepbible-lexicons",
      "lexicon",
      "STEPBible Brief Greek & Hebrew Lexicons",
      "Tyndale House",
      "TBESG / TBESH",
      "en",
      "CC-BY-4.0",
      "https://spdx.org/licenses/CC-BY-4.0.html",
      "STEPBible Brief Lexicons, Tyndale House (CC-BY-4.0).",
      "https://github.com/STEPBible/STEPBible-Data",
      true,
      [],
      None
    )
  ]

  ## Build 28 cross-references on Rom.8.28 so page 2 cursor pagination works
  var xref_targets = []
  var xv = 1
  while xv <= 28
    xref_targets = xref_targets.append(
      Json.Object({
        "target": Json.String("Ps.119.#{xv}"),
        "votes": Json.int(100 - xv)
      })
    )
    xv += 1
  end

  kvs = [
    jkv(
      "meta",
      "sync_meta",
      Json.Object({
        "formatVersion": Json.int(1),
        "release": Json.String("2026-11-05-6f37c5cc"),
        "parentRelease": Json.Null,
        "archiveSha256": Json.String("fixture-sha256"),
        "genesis": Json.Boolean(true)
      })
    ),
    jkv(
      "meta",
      "build_manifest",
      Json.Object({
        "release": Json.String("2026-11-05-6f37c5cc"),
        "archiveSha256": Json.String("fixture-sha256"),
        "loci": Json.Array([Json.String("soteriology")]),
        "textkeelMacroF1": Json.float(0.9) or Json.int(0)
      })
    ),
    jkv("meta", "catalog", Json.Object({"resources": Json.Array(catalog_list)})),
    jkv("meta", "books", Json.Array([Json.Object({"id": Json.String("Rom"), "name": Json.String("Romans")})])),
    jkv("meta", "versification:kjv", Json.Object({"system": Json.String("kjv")})),

    jkv(
      "verses",
      "bsb|Rom|008|028",
      Json.Object({
        "verse": Json.int(28),
        "heading": Json.String("More Than Conquerors"),
        "blocks": Json.Array([Json.Object({"at": Json.int(0), "style": Json.String("p")})]),
        "text": Json.Array([
          Json.Object({
            "text": Json.String(
              "And we know that God works all things together for the good of those who love Him, who are called according to His purpose in Christ Jesus."
            )
          })
        ])
      })
    ),
    jkv(
      "verses",
      "bsb|Rom|008|029",
      Json.Object({
        "verse": Json.int(29),
        "text": Json.Array([
          Json.Object({
            "text": Json.String(
              "For those God foreknew, He also predestined to be conformed to the image of His Son."
            )
          })
        ])
      })
    ),
    jkv(
      "verses",
      "bsb|Rom|008|030",
      Json.Object({
        "verse": Json.int(30),
        "text": Json.Array([
          Json.Object({
            "text": Json.String(
              "And those He predestined, He also called; those He called, He also justified; those He justified, He also glorified."
            )
          })
        ])
      })
    ),
    jkv(
      "verses",
      "bsb|Rom|016|024",
      Json.Object({
        "verse": Json.int(24),
        "absent": Json.Boolean(true),
        "note": Json.String("Verse omitted in early manuscripts; included in KJV.")
      })
    ),
    jkv(
      "verses",
      "kjv|Rom|016|024",
      Json.Object({
        "verse": Json.int(24),
        "text": Json.Array([
          Json.Object({"text": Json.String("The grace of our Lord Jesus Christ be with you all. Amen.")})
        ])
      })
    ),
    jkv(
      "verses",
      "bsb|Matt|013|003",
      Json.Object({
        "verse": Json.int(3),
        "text": Json.Array([Json.Object({"text": Json.String("A sower went out to sow his seed.")})])
      })
    ),
    jkv(
      "verses",
      "bsb|Mark|004|003",
      Json.Object({
        "verse": Json.int(3),
        "text": Json.Array([Json.Object({"text": Json.String("Listen! A farmer went out to sow his seed.")})])
      })
    ),
    jkv(
      "verses",
      "bsb|Ps|023|006",
      Json.Object({
        "verse": Json.int(6),
        "text": Json.Array([
          Json.Object({
            "text": Json.String("Surely goodness and mercy shall follow me all the days of my life.")
          })
        ])
      })
    ),

    jkv(
      "commentary",
      "calvin-commentaries|Rom|008|028|00001",
      Json.Object({
        "ref": Json.String("Rom.8.28-Rom.8.30"),
        "paragraphs": Json.Array([
          Json.Array([
            Json.Object({
              "text": Json.String(
                "All things work together for good; # fake-heading [link](https://evil.test) is escaped."
              )
            })
          ])
        ]),
        "notes": Json.Array([])
      })
    ),
    jkv(
      "commentary",
      "calvin-commentaries|Matt|013|002|00001",
      Json.Object({
        "ref": Json.String("Matt.13.2-Matt.13.8"),
        "parallels": Json.Array([Json.String("Mark.4.1-Mark.4.12")]),
        "paragraphs": Json.Array([
          Json.Array([
            Json.Object({"text": Json.String("Christ teaches the multitude in the parable of the sower.")})
          ])
        ]),
        "notes": Json.Array([])
      })
    ),
    jkv(
      "commentary",
      "dickson|Rom|008|028|00001",
      Json.Object({
        "ref": Json.String("Rom.8.28"),
        "paragraphs": Json.Array([
          Json.Array([
            Json.Object({"text": Json.String("Whatsoever befalleth the godly is ordered for good.")})
          ])
        ]),
        "notes": Json.Array([])
      })
    ),
    jkv(
      "commentary_idx",
      "calvin-commentaries|Rom|008",
      Json.Array([Json.String("calvin-commentaries|Rom|008|028|00001")])
    ),
    jkv(
      "commentary_idx",
      "calvin-commentaries|Matt|013",
      Json.Array([Json.String("calvin-commentaries|Matt|013|002|00001")])
    ),
    jkv(
      "commentary_idx",
      "calvin-commentaries|Mark|004",
      Json.Array([Json.String("calvin-commentaries|Matt|013|002|00001")])
    ),
    jkv(
      "commentary_idx",
      "dickson|Rom|008",
      Json.Array([Json.String("dickson|Rom|008|028|00001")])
    ),
    jkv(
      "commentary_by_chapter",
      "Rom|008",
      Json.Array([
        Json.Object({
          "resourceId": Json.String("calvin-commentaries"),
          "sections": Json.int(1),
          "hasParallels": Json.Boolean(false)
        }),
        Json.Object({
          "resourceId": Json.String("dickson"),
          "sections": Json.int(1),
          "hasParallels": Json.Boolean(false)
        })
      ])
    ),
    jkv(
      "commentary_by_chapter",
      "Mark|004",
      Json.Array([
        Json.Object({
          "resourceId": Json.String("calvin-commentaries"),
          "sections": Json.int(1),
          "hasParallels": Json.Boolean(true)
        })
      ])
    ),

    jkv(
      "confessions",
      "article|hc|Q1",
      Json.Object({
        "id": Json.String("Q1"),
        "label": Json.String("Question 1"),
        "divisionId": Json.String("LD1"),
        "divisionTitle": Json.String("Lord's Day 1"),
        "question": Json.Array([
          Json.Object({"text": Json.String("What is thy only comfort in life and death?")})
        ]),
        "paragraphs": Json.Array([
          Json.Array([
            Json.Object({
              "text": Json.String(
                "That I with body and soul, both in life and death, am not my own, but belong unto my faithful Saviour Jesus Christ."
              )
            })
          ])
        ]),
        "proofs": Json.Array([
          Json.Object({
            "label": Json.String("a"),
            "refs": Json.Array([Json.String("Rom.8.28")])
          })
        ])
      })
    ),
    jkv(
      "confessions",
      "article|wcf|3.6",
      Json.Object({
        "id": Json.String("3.6"),
        "label": Json.String("Chapter III, Section VI"),
        "divisionId": Json.String("3"),
        "divisionTitle": Json.String("Chapter III: Of God's Eternal Decree"),
        "paragraphs": Json.Array([
          Json.Array([
            Json.Object({
              "text": Json.String(
                "As God hath appointed the elect unto glory, so hath he foreordained all the means thereunto."
              )
            })
          ])
        ]),
        "proofs": Json.Array([
          Json.Object({
            "label": Json.String("a"),
            "refs": Json.Array([Json.String("Rom.8.28-Rom.8.30")])
          })
        ])
      })
    ),
    jkv(
      "confessions",
      "outline|hc",
      Json.Object({
        "resourceId": Json.String("hc"),
        "title": Json.String("Heidelberg Catechism"),
        "divisions": Json.Array([
          Json.Object({
            "id": Json.String("LD1"),
            "title": Json.String("Lord's Day 1"),
            "articles": Json.Array([
              Json.Object({
                "id": Json.String("Q1"),
                "label": Json.String("Question 1"),
                "locus": Json.String("soteriology")
              })
            ])
          })
        ])
      })
    ),
    jkv(
      "confessions",
      "outline|wcf",
      Json.Object({
        "resourceId": Json.String("wcf"),
        "abbreviation": Json.String("WCF"),
        "title": Json.String("Westminster Confession of Faith"),
        "divisions": Json.Array([
          Json.Object({
            "id": Json.String("3"),
            "title": Json.String("Chapter III: Of God's Eternal Decree"),
            "articles": Json.Array([
              Json.Object({
                "id": Json.String("3.6"),
                "label": Json.String("Chapter III, Section VI"),
                "locus": Json.String("soteriology")
              })
            ])
          })
        ])
      })
    ),
    jkv(
      "confession_by_verse",
      "Rom|008|028",
      Json.Array([
        Json.Object({
          "resourceId": Json.String("wcf"),
          "articleId": Json.String("3.6"),
          "label": Json.String("Chapter III, Section VI"),
          "locus": Json.String("soteriology")
        }),
        Json.Object({
          "resourceId": Json.String("hc"),
          "articleId": Json.String("Q1"),
          "label": Json.String("Question 1"),
          "locus": Json.String("soteriology")
        })
      ])
    ),

    jkv("xrefs", "Rom|008|028", Json.Array(xref_targets)),
    jkv(
      "xref_stats",
      "Rom|008|028",
      Json.Object({
        "out": Json.int(28),
        "in": Json.int(15),
        "total": Json.int(43),
        "wOut": Json.int(1200),
        "wIn": Json.int(800),
        "wTotal": Json.int(2000),
        "ot": Json.int(10),
        "nt": Json.int(18),
        "cross": Json.int(10),
        "rank": Json.int(12)
      })
    ),

    jkv(
      "words",
      "Rom|008|028",
      Json.Object({
        "resourceId": Json.String("sblgnt"),
        "language": Json.String("grc"),
        "verse": Json.int(28),
        "words": Json.Array([
          Json.Object({
            "position": Json.int(1),
            "surface": Json.String("οἴδαμεν"),
            "transliteration": Json.String("oidamen"),
            "lemma": Json.String("οἶδα"),
            "strongs": Json.String("G1492"),
            "stepStrongs": Json.String("G1492G"),
            "morphology": Json.String("V-RAI-1P"),
            "gloss": Json.String("we know"),
            "editions": Json.Array([Json.String("sblgnt"), Json.String("stepbible-tagnt")])
          }),
          Json.Object({
            "position": Json.int(2),
            "surface": Json.String("ἀγαπῶσιν"),
            "transliteration": Json.String("agapōsin"),
            "lemma": Json.String("ἀγάπη"),
            "strongs": Json.String("G0026"),
            "stepStrongs": Json.String("G0026"),
            "morphology": Json.String("V-PAP-DPM"),
            "gloss": Json.String("love"),
            "editions": Json.Array([Json.String("sblgnt"), Json.String("stepbible-tagnt")])
          })
        ]),
        "notes": Json.Array([])
      })
    ),
    jkv(
      "words",
      "Gen|001|001",
      Json.Object({
        "resourceId": Json.String("stepbible-tahot"),
        "language": Json.String("hbo"),
        "verse": Json.int(1),
        "words": Json.Array([
          Json.Object({
            "position": Json.int(1),
            "surface": Json.String("בְּרֵאשִׁית"),
            "transliteration": Json.String("bereshit"),
            "lemma": Json.String("רֵאשִׁית"),
            "strongs": Json.String("H7225"),
            "stepStrongs": Json.String("H7225"),
            "morphology": Json.String("HR/Ncfsa"),
            "gloss": Json.String("beginning"),
            "editions": Json.Array([Json.String("stepbible-tahot")])
          })
        ]),
        "notes": Json.Array([])
      })
    ),

    jkv(
      "lexicon",
      "G1492G",
      Json.Object({
        "resourceId": Json.String("stepbible-lexicons"),
        "stepStrongs": Json.String("G1492G"),
        "strongs": Json.String("G1492"),
        "lemma": Json.String("οἶδα"),
        "transliteration": Json.String("oida"),
        "gloss": Json.String("to know"),
        "definition": Json.String("To know, understand, perceive."),
        "occurrenceCount": Json.int(318),
        "distinctVerses": Json.int(280)
      })
    ),
    jkv(
      "lexicon",
      "G6063",
      Json.Object({
        "resourceId": Json.String("stepbible-lexicons"),
        "stepStrongs": Json.String("G6063"),
        "strongs": Json.String("G1492"),
        "lemma": Json.String("συνείδησις"),
        "transliteration": Json.String("syneidēsis"),
        "gloss": Json.String("be aware"),
        "definition": Json.String("STEPBible disambiguated form under G1492."),
        "occurrenceCount": Json.int(2),
        "distinctVerses": Json.int(2)
      })
    ),
    jkv(
      "lexicon",
      "G0026",
      Json.Object({
        "resourceId": Json.String("stepbible-lexicons"),
        "stepStrongs": Json.String("G0026"),
        "strongs": Json.String("G0026"),
        "lemma": Json.String("ἀγάπη"),
        "transliteration": Json.String("agapē"),
        "gloss": Json.String("love"),
        "definition": Json.String("Self-giving love, especially God's love in Christ."),
        "occurrenceCount": Json.int(116),
        "distinctVerses": Json.int(105)
      })
    ),
    jkv(
      "lexicon",
      "H2617A",
      Json.Object({
        "resourceId": Json.String("stepbible-lexicons"),
        "stepStrongs": Json.String("H2617A"),
        "strongs": Json.String("H2617"),
        "lemma": Json.String("חֶסֶד"),
        "transliteration": Json.String("chesed"),
        "gloss": Json.String("steadfast love"),
        "definition": Json.String("Covenant lovingkindness, mercy, faithfulness."),
        "occurrenceCount": Json.int(248),
        "distinctVerses": Json.int(240)
      })
    ),
    jkv("lexicon_classic", "G1492", Json.Array([Json.String("G1492G"), Json.String("G6063")])),
    jkv("lexicon_classic", "G26", Json.Array([Json.String("G0026")])),
    jkv("lexicon_classic", "G0026", Json.Array([Json.String("G0026")])),
    jkv("lexicon_classic", "H2617", Json.Array([Json.String("H2617A")])),

    jkv(
      "concordance_summary",
      "s:G0026",
      Json.Object({
        "strongs": Json.String("G0026"),
        "lexStep": Json.String("G0026"),
        "lang": Json.String("grc"),
        "lemma": Json.String("ἀγάπη"),
        "gloss": Json.String("love"),
        "total": Json.int(116),
        "ot": Json.int(0),
        "nt": Json.int(116),
        "distinctVerses": Json.int(105),
        "distinctBooks": Json.int(19),
        "crasis": Json.int(0),
        "byBook": Json.Array([
          Json.Array([Json.String("Rom"), Json.int(9), Json.int(9)])
        ])
      })
    ),
    jkv(
      "concordance_summary",
      "l:αγαπη",
      Json.Object({
        "foldedLemma": Json.String("αγαπη"),
        "lang": Json.String("grc"),
        "total": Json.int(116),
        "distinctVerses": Json.int(105),
        "distinctBooks": Json.int(19),
        "firstStrongs": Json.String("G0026")
      })
    ),
    jkv(
      "concordance_summary",
      "s:H2617A",
      Json.Object({
        "strongs": Json.String("H2617A"),
        "lexStep": Json.String("H2617A"),
        "lang": Json.String("hbo"),
        "lemma": Json.String("חֶסֶד"),
        "gloss": Json.String("steadfast love"),
        "total": Json.int(248),
        "ot": Json.int(248),
        "nt": Json.int(0),
        "distinctVerses": Json.int(240),
        "distinctBooks": Json.int(20),
        "crasis": Json.int(0),
        "byBook": Json.Array([
          Json.Array([Json.String("Ps"), Json.int(127), Json.int(125)])
        ])
      })
    ),
    jkv(
      "concordance_strongs",
      "G0026|45|008|028|002",
      Json.Object({
        "ref": Json.String("Rom.8.28"),
        "book": Json.String("Rom"),
        "chapter": Json.int(8),
        "verse": Json.int(28),
        "pos": Json.int(2),
        "surface": Json.String("ἀγαπῶσιν"),
        "lemma": Json.String("ἀγάπη"),
        "morph": Json.String("V-PAP-DPM"),
        "gloss": Json.String("love"),
        "lexStep": Json.String("G0026"),
        "crasis": Json.Boolean(false)
      })
    ),
    jkv(
      "concordance_strongs",
      "H2617A|19|023|006|003",
      Json.Object({
        "ref": Json.String("Ps.23.6"),
        "book": Json.String("Ps"),
        "chapter": Json.int(23),
        "verse": Json.int(6),
        "pos": Json.int(3),
        "surface": Json.String("וָחֶסֶד"),
        "lemma": Json.String("חֶסֶד"),
        "morph": Json.String("HC/Ncmsa"),
        "gloss": Json.String("steadfast love"),
        "lexStep": Json.String("H2617A"),
        "crasis": Json.Boolean(false)
      })
    ),
    jkv(
      "concordance_lemma",
      "αγαπη|45|008|028|002",
      Json.Object({
        "ref": Json.String("Rom.8.28"),
        "book": Json.String("Rom"),
        "chapter": Json.int(8),
        "verse": Json.int(28),
        "pos": Json.int(2),
        "surface": Json.String("ἀγαπῶσιν"),
        "lemma": Json.String("ἀγάπη"),
        "morph": Json.String("V-PAP-DPM"),
        "gloss": Json.String("love"),
        "lexStep": Json.String("G0026"),
        "crasis": Json.Boolean(false)
      })
    ),

    jkv(
      "verse_meta",
      "Rom|008|028",
      Json.Object({
        "wOrig": Json.int(2),
        "trDiff": Json.int(0),
        "hasTrNote": Json.Boolean(false),
        "xrefOut": Json.int(28),
        "xrefIn": Json.int(15),
        "xrefTot": Json.int(43),
        "xrefVotes": Json.int(1200),
        "xrefCross": Json.int(10),
        "xrefRank": Json.int(12),
        "confCnt": Json.int(2),
        "commCnt": Json.int(2)
      })
    ),
    jkv(
      "doctrinal_tags",
      "ch|Rom|008",
      Json.Object({
        "chapterKey": Json.String("Rom.8"),
        "topLocus": Json.String("soteriology"),
        "confidence": Json.float(0.92) or Json.int(0),
        "topPhrases": Json.Array([Json.Object({"phrase": Json.String("predestined")})]),
        "probs": Json.Object({"soteriology": Json.float(0.92) or Json.int(0)})
      })
    ),
    jkv(
      "doctrinal_tags",
      "locus|soteriology|080000|ch:Rom.8",
      Json.Object({
        "locus": Json.String("soteriology"),
        "target": Json.String("ch:Rom.8"),
        "score": Json.float(0.92) or Json.int(0)
      })
    )
  ]

  var tx = Modb.begin_write(store0)
  for (bkt, k, v) in kvs
    tx = case Modb.tx_put(tx, bkt, k, v)
      Ok(nt): nt
      Error(_): stop "tx_put fixture"
    end
  end
  store1 = case Modb.commit(tx)
    Ok(s): s
    Error(_): stop "commit fixture kvs"
  end

  fts_docs = [
    Fts.DocumentInput(
      doc_id: "verse:bsb|Rom|008|028",
      scope: "translation:bsb",
      fields: [
        Fts.FieldInput(name: "title", text: "Rom 8:28", weight: 3),
        Fts.FieldInput(
          name: "body",
          text: "And we know that God works all things together for the good of those who love Him, who are called according to His purpose in Christ Jesus.",
          weight: 1
        )
      ]
    ),
    Fts.DocumentInput(
      doc_id: "verse:bsb|Rom|008|029",
      scope: "translation:bsb",
      fields: [
        Fts.FieldInput(name: "title", text: "Rom 8:29", weight: 3),
        Fts.FieldInput(
          name: "body",
          text: "For those God foreknew, He also predestined to be conformed to the image of His Son.",
          weight: 1
        )
      ]
    ),
    Fts.DocumentInput(
      doc_id: "comm:calvin-commentaries|Rom|008|028|00001",
      scope: "commentary:calvin-commentaries",
      fields: [
        Fts.FieldInput(name: "title", text: "calvin-commentaries Rom.8.28-Rom.8.30", weight: 3),
        Fts.FieldInput(
          name: "body",
          text: "All things work together for good to the elect.",
          weight: 1
        )
      ]
    ),
    Fts.DocumentInput(
      doc_id: "conf:hc|Q1",
      scope: "confession:hc",
      fields: [
        Fts.FieldInput(name: "title", text: "HC Q1 Question 1", weight: 3),
        Fts.FieldInput(
          name: "body",
          text: "What is thy only comfort in life and death? That I belong unto my faithful Saviour Jesus Christ.",
          weight: 1
        )
      ]
    ),
    Fts.DocumentInput(
      doc_id: "orig:sblgnt|Rom|008|028",
      scope: "original:grc",
      fields: [
        Fts.FieldInput(name: "title", text: "Rom 8:28 (grc)", weight: 3),
        Fts.FieldInput(name: "body", text: "οἴδαμεν ἀγάπη", weight: 1)
      ]
    ),
    Fts.DocumentInput(
      doc_id: "orig:stepbible-tahot|Gen|001|001",
      scope: "original:hbo",
      fields: [
        Fts.FieldInput(name: "title", text: "Gen 1:1 (hbo)", weight: 3),
        Fts.FieldInput(name: "body", text: "בְּרֵאשִׁית יְהוָה", weight: 1)
      ]
    )
  ]
  _ = case Fts.index_documents(store1, Fts.index("corpus"), fts_docs)
    Ok(s): s
    Error(_): stop "index fts fixture"
  end
  path
end

## Default test environment map pointing `CORPUS_PATH` at `dist/corpus.modb`.
fn default_test_env_map() : Map(Text, Text)
  {
    "ORIGIN": "https://reformed-bible.test",
    "CORPUS_PATH": "dist/corpus.modb",
    "RATE_LIMIT_DB": "data/rate-limits.modb",
    "MCP_SESSION_SECRET": "test-session-secret-0123456789abcdef",
    "RATE_LIMIT_API_MAX": "120",
    "RATE_LIMIT_MCP_MAX": "60",
    "RATE_LIMIT_VENDOR_MAX": "600"
  }
end
