## Frozen 66-book KJV canon, URL slug mapping, and canonical site path helpers.
module Domain.Books
expose BookInfo(..),
all_books,
book_by_osis,
book_by_slug,
book_by_ordinal,
is_book_id?,
chapter_count,
verse_count,
is_single_chapter_book?,
reserved_paths,
passage_path,
confession_path,
confession_article_path

## Complete canonical metadata and KJV chapter-verse table for one biblical book.
struct BookInfo
  id: Text
  ordinal: Int
  name: Text
  chapter_name: Text
  slug: Text
  testament: Text
  chapter_verses: List(Int)
end

## Frozen 66-book KJV versification table (`1,189` chapters, `31,102` verses) matching v1 contracts.
fn all_books() : List(BookInfo)
  [
    BookInfo(
      id: "Gen",
      ordinal: 1,
      name: "Genesis",
      chapter_name: "Genesis",
      slug: "genesis",
      testament: "OT",
      chapter_verses: [
        31, 25, 24, 26, 32, 22, 24, 22, 29, 32,
        32, 20, 18, 24, 21, 16, 27, 33, 38, 18,
        34, 24, 20, 67, 34, 35, 46, 22, 35, 43,
        55, 32, 20, 31, 29, 43, 36, 30, 23, 23,
        57, 38, 34, 34, 28, 34, 31, 22, 33, 26
      ]
    ),
    BookInfo(
      id: "Exod",
      ordinal: 2,
      name: "Exodus",
      chapter_name: "Exodus",
      slug: "exodus",
      testament: "OT",
      chapter_verses: [
        22, 25, 22, 31, 23, 30, 25, 32, 35, 29,
        10, 51, 22, 31, 27, 36, 16, 27, 25, 26,
        36, 31, 33, 18, 40, 37, 21, 43, 46, 38,
        18, 35, 23, 35, 35, 38, 29, 31, 43, 38
      ]
    ),
    BookInfo(
      id: "Lev",
      ordinal: 3,
      name: "Leviticus",
      chapter_name: "Leviticus",
      slug: "leviticus",
      testament: "OT",
      chapter_verses: [
        17, 16, 17, 35, 19, 30, 38, 36, 24, 20,
        47, 8, 59, 57, 33, 34, 16, 30, 37, 27,
        24, 33, 44, 23, 55, 46, 34
      ]
    ),
    BookInfo(
      id: "Num",
      ordinal: 4,
      name: "Numbers",
      chapter_name: "Numbers",
      slug: "numbers",
      testament: "OT",
      chapter_verses: [
        54, 34, 51, 49, 31, 27, 89, 26, 23, 36,
        35, 16, 33, 45, 41, 50, 13, 32, 22, 29,
        35, 41, 30, 25, 18, 65, 23, 31, 40, 16,
        54, 42, 56, 29, 34, 13
      ]
    ),
    BookInfo(
      id: "Deut",
      ordinal: 5,
      name: "Deuteronomy",
      chapter_name: "Deuteronomy",
      slug: "deuteronomy",
      testament: "OT",
      chapter_verses: [
        46, 37, 29, 49, 33, 25, 26, 20, 29, 22,
        32, 32, 18, 29, 23, 22, 20, 22, 21, 20,
        23, 30, 25, 22, 19, 19, 26, 68, 29, 20,
        30, 52, 29, 12
      ]
    ),
    BookInfo(
      id: "Josh",
      ordinal: 6,
      name: "Joshua",
      chapter_name: "Joshua",
      slug: "joshua",
      testament: "OT",
      chapter_verses: [
        18, 24, 17, 24, 15, 27, 26, 35, 27, 43,
        23, 24, 33, 15, 63, 10, 18, 28, 51, 9,
        45, 34, 16, 33
      ]
    ),
    BookInfo(
      id: "Judg",
      ordinal: 7,
      name: "Judges",
      chapter_name: "Judges",
      slug: "judges",
      testament: "OT",
      chapter_verses: [
        36, 23, 31, 24, 31, 40, 25, 35, 57, 18,
        40, 15, 25, 20, 20, 31, 13, 31, 30, 48,
        25
      ]
    ),
    BookInfo(
      id: "Ruth",
      ordinal: 8,
      name: "Ruth",
      chapter_name: "Ruth",
      slug: "ruth",
      testament: "OT",
      chapter_verses: [22, 23, 18, 22]
    ),
    BookInfo(
      id: "1Sam",
      ordinal: 9,
      name: "1 Samuel",
      chapter_name: "1 Samuel",
      slug: "1-samuel",
      testament: "OT",
      chapter_verses: [
        28, 36, 21, 22, 12, 21, 17, 22, 27, 27,
        15, 25, 23, 52, 35, 23, 58, 30, 24, 42,
        15, 23, 29, 22, 44, 25, 12, 25, 11, 31,
        13
      ]
    ),
    BookInfo(
      id: "2Sam",
      ordinal: 10,
      name: "2 Samuel",
      chapter_name: "2 Samuel",
      slug: "2-samuel",
      testament: "OT",
      chapter_verses: [
        27, 32, 39, 12, 25, 23, 29, 18, 13, 19,
        27, 31, 39, 33, 37, 23, 29, 33, 43, 26,
        22, 51, 39, 25
      ]
    ),
    BookInfo(
      id: "1Kgs",
      ordinal: 11,
      name: "1 Kings",
      chapter_name: "1 Kings",
      slug: "1-kings",
      testament: "OT",
      chapter_verses: [
        53, 46, 28, 34, 18, 38, 51, 66, 28, 29,
        43, 33, 34, 31, 34, 34, 24, 46, 21, 43,
        29, 53
      ]
    ),
    BookInfo(
      id: "2Kgs",
      ordinal: 12,
      name: "2 Kings",
      chapter_name: "2 Kings",
      slug: "2-kings",
      testament: "OT",
      chapter_verses: [
        18, 25, 27, 44, 27, 33, 20, 29, 37, 36,
        21, 21, 25, 29, 38, 20, 41, 37, 37, 21,
        26, 20, 37, 20, 30
      ]
    ),
    BookInfo(
      id: "1Chr",
      ordinal: 13,
      name: "1 Chronicles",
      chapter_name: "1 Chronicles",
      slug: "1-chronicles",
      testament: "OT",
      chapter_verses: [
        54, 55, 24, 43, 26, 81, 40, 40, 44, 14,
        47, 40, 14, 17, 29, 43, 27, 17, 19, 8,
        30, 19, 32, 31, 31, 32, 34, 21, 30
      ]
    ),
    BookInfo(
      id: "2Chr",
      ordinal: 14,
      name: "2 Chronicles",
      chapter_name: "2 Chronicles",
      slug: "2-chronicles",
      testament: "OT",
      chapter_verses: [
        17, 18, 17, 22, 14, 42, 22, 18, 31, 19,
        23, 16, 22, 15, 19, 14, 19, 34, 11, 37,
        20, 12, 21, 27, 28, 23, 9, 27, 36, 27,
        21, 33, 25, 33, 27, 23
      ]
    ),
    BookInfo(
      id: "Ezra",
      ordinal: 15,
      name: "Ezra",
      chapter_name: "Ezra",
      slug: "ezra",
      testament: "OT",
      chapter_verses: [11, 70, 13, 24, 17, 22, 28, 36, 15, 44]
    ),
    BookInfo(
      id: "Neh",
      ordinal: 16,
      name: "Nehemiah",
      chapter_name: "Nehemiah",
      slug: "nehemiah",
      testament: "OT",
      chapter_verses: [11, 20, 32, 23, 19, 19, 73, 18, 38, 39, 36, 47, 31]
    ),
    BookInfo(
      id: "Esth",
      ordinal: 17,
      name: "Esther",
      chapter_name: "Esther",
      slug: "esther",
      testament: "OT",
      chapter_verses: [22, 23, 15, 17, 14, 14, 10, 17, 32, 3]
    ),
    BookInfo(
      id: "Job",
      ordinal: 18,
      name: "Job",
      chapter_name: "Job",
      slug: "job",
      testament: "OT",
      chapter_verses: [
        22, 13, 26, 21, 27, 30, 21, 22, 35, 22,
        20, 25, 28, 22, 35, 22, 16, 21, 29, 29,
        34, 30, 17, 25, 6, 14, 23, 28, 25, 31,
        40, 22, 33, 37, 16, 33, 24, 41, 30, 24,
        34, 17
      ]
    ),
    BookInfo(
      id: "Ps",
      ordinal: 19,
      name: "Psalms",
      chapter_name: "Psalm",
      slug: "psalms",
      testament: "OT",
      chapter_verses: [
        6, 12, 8, 8, 12, 10, 17, 9, 20, 18,
        7, 8, 6, 7, 5, 11, 15, 50, 14, 9,
        13, 31, 6, 10, 22, 12, 14, 9, 11, 12,
        24, 11, 22, 22, 28, 12, 40, 22, 13, 17,
        13, 11, 5, 26, 17, 11, 9, 14, 20, 23,
        19, 9, 6, 7, 23, 13, 11, 11, 17, 12,
        8, 12, 11, 10, 13, 20, 7, 35, 36, 5,
        24, 20, 28, 23, 10, 12, 20, 72, 13, 19,
        16, 8, 18, 12, 13, 17, 7, 18, 52, 17,
        16, 15, 5, 23, 11, 13, 12, 9, 9, 5,
        8, 28, 22, 35, 45, 48, 43, 13, 31, 7,
        10, 10, 9, 8, 18, 19, 2, 29, 176, 7,
        8, 9, 4, 8, 5, 6, 5, 6, 8, 8,
        3, 18, 3, 3, 21, 26, 9, 8, 24, 13,
        10, 7, 12, 15, 21, 10, 20, 14, 9, 6
      ]
    ),
    BookInfo(
      id: "Prov",
      ordinal: 20,
      name: "Proverbs",
      chapter_name: "Proverbs",
      slug: "proverbs",
      testament: "OT",
      chapter_verses: [
        33, 22, 35, 27, 23, 35, 27, 36, 18, 32,
        31, 28, 25, 35, 33, 33, 28, 24, 29, 30,
        31, 29, 35, 34, 28, 28, 27, 28, 27, 33,
        31
      ]
    ),
    BookInfo(
      id: "Eccl",
      ordinal: 21,
      name: "Ecclesiastes",
      chapter_name: "Ecclesiastes",
      slug: "ecclesiastes",
      testament: "OT",
      chapter_verses: [18, 26, 22, 16, 20, 12, 29, 17, 18, 20, 10, 14]
    ),
    BookInfo(
      id: "Song",
      ordinal: 22,
      name: "Song of Solomon",
      chapter_name: "Song of Solomon",
      slug: "song-of-solomon",
      testament: "OT",
      chapter_verses: [17, 17, 11, 16, 16, 13, 13, 14]
    ),
    BookInfo(
      id: "Isa",
      ordinal: 23,
      name: "Isaiah",
      chapter_name: "Isaiah",
      slug: "isaiah",
      testament: "OT",
      chapter_verses: [
        31, 22, 26, 6, 30, 13, 25, 22, 21, 34,
        16, 6, 22, 32, 9, 14, 14, 7, 25, 6,
        17, 25, 18, 23, 12, 21, 13, 29, 24, 33,
        9, 20, 24, 17, 10, 22, 38, 22, 8, 31,
        29, 25, 28, 28, 25, 13, 15, 22, 26, 11,
        23, 15, 12, 17, 13, 12, 21, 14, 21, 22,
        11, 12, 19, 12, 25, 24
      ]
    ),
    BookInfo(
      id: "Jer",
      ordinal: 24,
      name: "Jeremiah",
      chapter_name: "Jeremiah",
      slug: "jeremiah",
      testament: "OT",
      chapter_verses: [
        19, 37, 25, 31, 31, 30, 34, 22, 26, 25,
        23, 17, 27, 22, 21, 21, 27, 23, 15, 18,
        14, 30, 40, 10, 38, 24, 22, 17, 32, 24,
        40, 44, 26, 22, 19, 32, 21, 28, 18, 16,
        18, 22, 13, 30, 5, 28, 7, 47, 39, 46,
        64, 34
      ]
    ),
    BookInfo(
      id: "Lam",
      ordinal: 25,
      name: "Lamentations",
      chapter_name: "Lamentations",
      slug: "lamentations",
      testament: "OT",
      chapter_verses: [22, 22, 66, 22, 22]
    ),
    BookInfo(
      id: "Ezek",
      ordinal: 26,
      name: "Ezekiel",
      chapter_name: "Ezekiel",
      slug: "ezekiel",
      testament: "OT",
      chapter_verses: [
        28, 10, 27, 17, 17, 14, 27, 18, 11, 22,
        25, 28, 23, 23, 8, 63, 24, 32, 14, 49,
        32, 31, 49, 27, 17, 21, 36, 26, 21, 26,
        18, 32, 33, 31, 15, 38, 28, 23, 29, 49,
        26, 20, 27, 31, 25, 24, 23, 35
      ]
    ),
    BookInfo(
      id: "Dan",
      ordinal: 27,
      name: "Daniel",
      chapter_name: "Daniel",
      slug: "daniel",
      testament: "OT",
      chapter_verses: [21, 49, 30, 37, 31, 28, 28, 27, 27, 21, 45, 13]
    ),
    BookInfo(
      id: "Hos",
      ordinal: 28,
      name: "Hosea",
      chapter_name: "Hosea",
      slug: "hosea",
      testament: "OT",
      chapter_verses: [11, 23, 5, 19, 15, 11, 16, 14, 17, 15, 12, 14, 16, 9]
    ),
    BookInfo(
      id: "Joel",
      ordinal: 29,
      name: "Joel",
      chapter_name: "Joel",
      slug: "joel",
      testament: "OT",
      chapter_verses: [20, 32, 21]
    ),
    BookInfo(
      id: "Amos",
      ordinal: 30,
      name: "Amos",
      chapter_name: "Amos",
      slug: "amos",
      testament: "OT",
      chapter_verses: [15, 16, 15, 13, 27, 14, 17, 14, 15]
    ),
    BookInfo(
      id: "Obad",
      ordinal: 31,
      name: "Obadiah",
      chapter_name: "Obadiah",
      slug: "obadiah",
      testament: "OT",
      chapter_verses: [21]
    ),
    BookInfo(
      id: "Jonah",
      ordinal: 32,
      name: "Jonah",
      chapter_name: "Jonah",
      slug: "jonah",
      testament: "OT",
      chapter_verses: [17, 10, 10, 11]
    ),
    BookInfo(
      id: "Mic",
      ordinal: 33,
      name: "Micah",
      chapter_name: "Micah",
      slug: "micah",
      testament: "OT",
      chapter_verses: [16, 13, 12, 13, 15, 16, 20]
    ),
    BookInfo(
      id: "Nah",
      ordinal: 34,
      name: "Nahum",
      chapter_name: "Nahum",
      slug: "nahum",
      testament: "OT",
      chapter_verses: [15, 13, 19]
    ),
    BookInfo(
      id: "Hab",
      ordinal: 35,
      name: "Habakkuk",
      chapter_name: "Habakkuk",
      slug: "habakkuk",
      testament: "OT",
      chapter_verses: [17, 20, 19]
    ),
    BookInfo(
      id: "Zeph",
      ordinal: 36,
      name: "Zephaniah",
      chapter_name: "Zephaniah",
      slug: "zephaniah",
      testament: "OT",
      chapter_verses: [18, 15, 20]
    ),
    BookInfo(
      id: "Hag",
      ordinal: 37,
      name: "Haggai",
      chapter_name: "Haggai",
      slug: "haggai",
      testament: "OT",
      chapter_verses: [15, 23]
    ),
    BookInfo(
      id: "Zech",
      ordinal: 38,
      name: "Zechariah",
      chapter_name: "Zechariah",
      slug: "zechariah",
      testament: "OT",
      chapter_verses: [21, 13, 10, 14, 11, 15, 14, 23, 17, 12, 17, 14, 9, 21]
    ),
    BookInfo(
      id: "Mal",
      ordinal: 39,
      name: "Malachi",
      chapter_name: "Malachi",
      slug: "malachi",
      testament: "OT",
      chapter_verses: [14, 17, 18, 6]
    ),
    BookInfo(
      id: "Matt",
      ordinal: 40,
      name: "Matthew",
      chapter_name: "Matthew",
      slug: "matthew",
      testament: "NT",
      chapter_verses: [
        25, 23, 17, 25, 48, 34, 29, 34, 38, 42,
        30, 50, 58, 36, 39, 28, 27, 35, 30, 34,
        46, 46, 39, 51, 46, 75, 66, 20
      ]
    ),
    BookInfo(
      id: "Mark",
      ordinal: 41,
      name: "Mark",
      chapter_name: "Mark",
      slug: "mark",
      testament: "NT",
      chapter_verses: [45, 28, 35, 41, 43, 56, 37, 38, 50, 52, 33, 44, 37, 72, 47, 20]
    ),
    BookInfo(
      id: "Luke",
      ordinal: 42,
      name: "Luke",
      chapter_name: "Luke",
      slug: "luke",
      testament: "NT",
      chapter_verses: [
        80, 52, 38, 44, 39, 49, 50, 56, 62, 42,
        54, 59, 35, 35, 32, 31, 37, 43, 48, 47,
        38, 71, 56, 53
      ]
    ),
    BookInfo(
      id: "John",
      ordinal: 43,
      name: "John",
      chapter_name: "John",
      slug: "john",
      testament: "NT",
      chapter_verses: [
        51, 25, 36, 54, 47, 71, 53, 59, 41, 42,
        57, 50, 38, 31, 27, 33, 26, 40, 42, 31,
        25
      ]
    ),
    BookInfo(
      id: "Acts",
      ordinal: 44,
      name: "Acts",
      chapter_name: "Acts",
      slug: "acts",
      testament: "NT",
      chapter_verses: [
        26, 47, 26, 37, 42, 15, 60, 40, 43, 48,
        30, 25, 52, 28, 41, 40, 34, 28, 41, 38,
        40, 30, 35, 27, 27, 32, 44, 31
      ]
    ),
    BookInfo(
      id: "Rom",
      ordinal: 45,
      name: "Romans",
      chapter_name: "Romans",
      slug: "romans",
      testament: "NT",
      chapter_verses: [32, 29, 31, 25, 21, 23, 25, 39, 33, 21, 36, 21, 14, 23, 33, 27]
    ),
    BookInfo(
      id: "1Cor",
      ordinal: 46,
      name: "1 Corinthians",
      chapter_name: "1 Corinthians",
      slug: "1-corinthians",
      testament: "NT",
      chapter_verses: [31, 16, 23, 21, 13, 20, 40, 13, 27, 33, 34, 31, 13, 40, 58, 24]
    ),
    BookInfo(
      id: "2Cor",
      ordinal: 47,
      name: "2 Corinthians",
      chapter_name: "2 Corinthians",
      slug: "2-corinthians",
      testament: "NT",
      chapter_verses: [24, 17, 18, 18, 21, 18, 16, 24, 15, 18, 33, 21, 14]
    ),
    BookInfo(
      id: "Gal",
      ordinal: 48,
      name: "Galatians",
      chapter_name: "Galatians",
      slug: "galatians",
      testament: "NT",
      chapter_verses: [24, 21, 29, 31, 26, 18]
    ),
    BookInfo(
      id: "Eph",
      ordinal: 49,
      name: "Ephesians",
      chapter_name: "Ephesians",
      slug: "ephesians",
      testament: "NT",
      chapter_verses: [23, 22, 21, 32, 33, 24]
    ),
    BookInfo(
      id: "Phil",
      ordinal: 50,
      name: "Philippians",
      chapter_name: "Philippians",
      slug: "philippians",
      testament: "NT",
      chapter_verses: [30, 30, 21, 23]
    ),
    BookInfo(
      id: "Col",
      ordinal: 51,
      name: "Colossians",
      chapter_name: "Colossians",
      slug: "colossians",
      testament: "NT",
      chapter_verses: [29, 23, 25, 18]
    ),
    BookInfo(
      id: "1Thess",
      ordinal: 52,
      name: "1 Thessalonians",
      chapter_name: "1 Thessalonians",
      slug: "1-thessalonians",
      testament: "NT",
      chapter_verses: [10, 20, 13, 18, 28]
    ),
    BookInfo(
      id: "2Thess",
      ordinal: 53,
      name: "2 Thessalonians",
      chapter_name: "2 Thessalonians",
      slug: "2-thessalonians",
      testament: "NT",
      chapter_verses: [12, 17, 18]
    ),
    BookInfo(
      id: "1Tim",
      ordinal: 54,
      name: "1 Timothy",
      chapter_name: "1 Timothy",
      slug: "1-timothy",
      testament: "NT",
      chapter_verses: [20, 15, 16, 16, 25, 21]
    ),
    BookInfo(
      id: "2Tim",
      ordinal: 55,
      name: "2 Timothy",
      chapter_name: "2 Timothy",
      slug: "2-timothy",
      testament: "NT",
      chapter_verses: [18, 26, 17, 22]
    ),
    BookInfo(
      id: "Titus",
      ordinal: 56,
      name: "Titus",
      chapter_name: "Titus",
      slug: "titus",
      testament: "NT",
      chapter_verses: [16, 15, 15]
    ),
    BookInfo(
      id: "Phlm",
      ordinal: 57,
      name: "Philemon",
      chapter_name: "Philemon",
      slug: "philemon",
      testament: "NT",
      chapter_verses: [25]
    ),
    BookInfo(
      id: "Heb",
      ordinal: 58,
      name: "Hebrews",
      chapter_name: "Hebrews",
      slug: "hebrews",
      testament: "NT",
      chapter_verses: [14, 18, 19, 16, 14, 20, 28, 13, 28, 39, 40, 29, 25]
    ),
    BookInfo(
      id: "Jas",
      ordinal: 59,
      name: "James",
      chapter_name: "James",
      slug: "james",
      testament: "NT",
      chapter_verses: [27, 26, 18, 17, 20]
    ),
    BookInfo(
      id: "1Pet",
      ordinal: 60,
      name: "1 Peter",
      chapter_name: "1 Peter",
      slug: "1-peter",
      testament: "NT",
      chapter_verses: [25, 25, 22, 19, 14]
    ),
    BookInfo(
      id: "2Pet",
      ordinal: 61,
      name: "2 Peter",
      chapter_name: "2 Peter",
      slug: "2-peter",
      testament: "NT",
      chapter_verses: [21, 22, 18]
    ),
    BookInfo(
      id: "1John",
      ordinal: 62,
      name: "1 John",
      chapter_name: "1 John",
      slug: "1-john",
      testament: "NT",
      chapter_verses: [10, 29, 24, 21, 21]
    ),
    BookInfo(
      id: "2John",
      ordinal: 63,
      name: "2 John",
      chapter_name: "2 John",
      slug: "2-john",
      testament: "NT",
      chapter_verses: [13]
    ),
    BookInfo(
      id: "3John",
      ordinal: 64,
      name: "3 John",
      chapter_name: "3 John",
      slug: "3-john",
      testament: "NT",
      chapter_verses: [14]
    ),
    BookInfo(
      id: "Jude",
      ordinal: 65,
      name: "Jude",
      chapter_name: "Jude",
      slug: "jude",
      testament: "NT",
      chapter_verses: [25]
    ),
    BookInfo(
      id: "Rev",
      ordinal: 66,
      name: "Revelation",
      chapter_name: "Revelation",
      slug: "revelation",
      testament: "NT",
      chapter_verses: [
        20, 29, 22, 11, 14, 17, 17, 13, 21, 11,
        19, 17, 18, 20, 8, 21, 18, 24, 21, 15,
        27, 21
      ]
    )
  ]
end

## Looks up a canonical book by exact OSIS ID (e.g. `"Rom"`, `"Ps"`, `"1Cor"`).
fn book_by_osis(id: Text) : Option(BookInfo)
  for b in all_books()
    return Some(b) if b.id == id
  end
  None
end

## Looks up a canonical book by frozen web slug (e.g. `"romans"`, `"1-corinthians"`).
fn book_by_slug(slug: Text) : Option(BookInfo)
  clean = slug.trim.ascii_lowercase
  for b in all_books()
    return Some(b) if b.slug == clean
  end
  None
end

## Looks up a canonical book by 1-based ordinal (`1..66`).
fn book_by_ordinal(ordinal: Int) : Option(BookInfo)
  all_books().get(ordinal - 1)
end

## True when `id` is one of the 66 OSIS book identifiers.
fn is_book_id?(id: Text) : Bool
  book_by_osis(id) != None
end

## Number of chapters in `book` under KJV versification (`0` if unknown).
fn chapter_count(book: Text) : Int
  case book_by_osis(book)
    Some(b): b.chapter_verses.size
    None: 0
  end
end

## Number of verses in `(book, chapter)` under KJV versification (`0` if out of range).
fn verse_count(book: Text, chapter: Int) : Int
  return 0 if chapter < 1
  case book_by_osis(book)
    Some(b): b.chapter_verses.get(chapter - 1) or 0
    None: 0
  end
end

## True for the five single-chapter books (`Obad`, `Phlm`, `2John`, `3John`, `Jude`).
fn is_single_chapter_book?(book: Text) : Bool
  chapter_count(book) == 1
end

## Top-level path prefixes reserved by API/MCP/discovery routes so book slugs never collide.
fn reserved_paths() : List(Text)
  [
    "v1",
    "mcp",
    "confessions",
    "assets",
    "search",
    "data",
    ".well-known",
    "health",
    "llms.txt",
    "llms-full.txt",
    "sitemap.xml",
    "robots.txt"
  ]
end

## Canonical web path for a Bible passage, matching v1 `passagePath` verbatim.
fn passage_path(
  start_book: Text,
  start_ch: Int,
  start_v: Int,
  end_book: Text,
  end_ch: Int,
  end_v: Int
) : Text
  slug = case book_by_osis(start_book)
    Some(b): b.slug
    None: start_book.ascii_lowercase
  end
  chap = "/#{slug}/#{start_ch}"
  same_ch = start_book == end_book and start_ch == end_ch
  return "#{chap}/#{start_v}" if not same_ch
  if start_v == 1 and end_v == verse_count(end_book, end_ch)
    chap
  else if start_v == end_v
    "#{chap}/#{start_v}"
  else
    "#{chap}/#{start_v}-#{end_v}"
  end
end

## Canonical web path for a confession outline page.
fn confession_path(confession_id: Text) : Text
  "/confessions/#{confession_id}"
end

fn digits_only?(raw: Text) : Bool
  return false if raw.empty?
  for b in raw.bytes.to_list
    c = b.to_int
    return false if c < 48 or c > 57
  end
  true
end

## Canonical web path for one confession or catechism article, matching v1 `confessionArticlePath`.
fn confession_article_path(confession_id: Text, article_id: Text) : Text
  base = confession_path(confession_id)
  return "#{base}/conclusion" if article_id == "Conclusion"
  if article_id.starts_with?("Q")
    rest = article_id.drop_prefix("Q") or article_id
    return "#{base}/#{rest}" if digits_only?(rest)
  end
  if article_id.starts_with?("Art")
    rest = article_id.drop_prefix("Art") or article_id
    return "#{base}/#{rest}" if digits_only?(rest)
  end
  parts = article_id.split(".")
  "#{base}/#{parts.join("/")}"
end

test "KJV canon totals 66 books, 1189 chapters, and 31102 verses with exact v1 URLs"
  bs = all_books()
  assert bs.size == 66
  var chs = 0
  var vs = 0
  for b in bs
    chs += b.chapter_verses.size
    for vc in b.chapter_verses
      vs += vc
    end
  end
  assert chs == 1189
  assert vs == 31102
  assert chapter_count("Rom") == 16
  assert verse_count("Rom", 8) == 39
  assert verse_count("Rom", 16) == 27
  assert verse_count("Ps", 119) == 176
  assert passage_path("Rom", 8, 28, "Rom", 8, 28) == "/romans/8/28"
  assert passage_path("Rom", 8, 1, "Rom", 8, 39) == "/romans/8"
  assert passage_path("Rom", 8, 28, "Rom", 8, 30) == "/romans/8/28-30"
  assert passage_path("Rom", 8, 28, "Rom", 9, 3) == "/romans/8/28"
  assert confession_article_path("wcf", "3.5") == "/confessions/wcf/3/5"
  assert confession_article_path("wsc", "Q30") == "/confessions/wsc/30"
  assert confession_article_path("bc", "Art16") == "/confessions/bc/16"
  assert confession_article_path("cd", "III-IV.4") == "/confessions/cd/III-IV/4"
  assert confession_article_path("cd", "Conclusion") == "/confessions/cd/conclusion"
end
