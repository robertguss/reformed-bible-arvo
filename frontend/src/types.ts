export interface TextRun {
  text: string;
  emphasis?: boolean;
}

export interface VerseRow {
  verse: number;
  heading?: string;
  text?: TextRun[];
  absent?: boolean;
  note?: string;
  blocks?: { at: number; style: string }[];
}

export interface Word {
  position: number;
  surface: string;
  transliteration?: string;
  lemma?: string;
  strongs?: string;
  stepStrongs?: string;
  morphology?: string;
  morphologyDecoded?: string;
  gloss?: string;
}

export interface VerseWords {
  resourceId: string;
  language: string;
  verse: number;
  words: Word[];
  notes: string[];
}

export interface LexiconEntry {
  resourceId: string;
  strongs: string;
  stepStrongs: string;
  lemma: string;
  transliteration?: string;
  gloss?: string;
  definition?: string;
  occurrenceCount?: number;
  distinctVerses?: number;
}

export interface Study {
  words: VerseWords[];
  lexicon: LexiconEntry[];
}

export interface Envelope<T> {
  items: { value: T; attribution: { resourceId: string } }[];
  resources: { resourceId: string; coverage: string }[];
  cursor?: string;
}

export interface ResolvedReference {
  display: string;
  url: string;
}

export interface Occurrence {
  ref: string;
  display: string;
  url: string;
  surface: string;
  morphologyDecoded?: string;
  bsbText?: string;
}

export interface Concordance {
  summary: {
    total: number;
    distinctVerses: number;
    distinctBooks: number;
    byBook: [string, number, number][];
  };
  occurrences: Occurrence[];
}

export type Paragraph = TextRun[];

export interface PassageLink {
  osis: string;
  display: string;
  url: string;
}

export interface CommentarySection {
  ref: string;
  display: string;
  url: string;
  parallels?: PassageLink[];
  part?: { index: number; of: number };
  paragraphs: Paragraph[];
  notes: Paragraph[];
}

export interface Commentary {
  work: string | null;
  available: { resourceId: string; sections: number; hasParallels: boolean }[];
  sections: CommentarySection[];
  cursor: string | null;
}

export interface ConfessionArticle {
  confession: string;
  abbreviation: string;
  articleId: string;
  citation: string;
  label: string;
  division: string;
  url: string;
  question?: Paragraph;
  paragraphs: Paragraph[];
  proofs?: { label?: string; wholeArticle?: boolean; refs: PassageLink[] }[];
}

export interface ArticleLink {
  citation: string;
  url: string;
}

export interface Outline {
  confession: string;
  abbreviation: string;
  title: string;
  divisions: {
    id: string;
    title: string;
    articles: { id: string; citation: string; label: string; url: string; question?: Paragraph }[];
  }[];
}

export interface Confessions {
  articles: ConfessionArticle[];
  total: number;
}

export interface CrossReference {
  from: string;
  target: string;
  display: string;
  url: string;
  votes: number;
}

export interface CrossReferences {
  items: CrossReference[];
  total: number;
  cursor: string | null;
}

export interface Column {
  id: string;
  verses: VerseRow[];
}

export interface PassageVerse {
  osis: string;
  verse: number;
  text?: TextRun[];
  absent?: boolean;
  note?: string;
}

export interface SearchHit {
  docId: string;
  kind: string;
  resourceId: string;
  ref: string;
  display: string;
  title: string;
  snippet: string;
  url: string;
}
