import { Link } from "@inertiajs/react";
import { useState } from "react";
import { type Book, chapterPath, withQuery } from "../lib/books";
import { Dialog } from "./Dialog";

interface Props {
  open: boolean;
  onClose: () => void;
  books: Book[];
  current: Book;
  translation: string;
}

export function BookPicker({ open, onClose, books, current, translation }: Props) {
  const [chosen, setChosen] = useState<Book | null>(null);
  const book = chosen ?? current;
  const close = () => {
    setChosen(null);
    onClose();
  };

  return (
    <Dialog open={open} onClose={close} label="Choose a book and chapter" className="sheet picker">
      <div className="flex items-center justify-between gap-4 font-sans">
        <h2 className="text-lg font-semibold">{book.name}</h2>
        <button type="button" className="btn" onClick={close}>
          Close
        </button>
      </div>
      <ol className="chapter-grid" aria-label={`Chapters of ${book.name}`}>
        {book.chapters.map((_, index) => (
          <li key={index}>
            <Link
              href={withQuery(chapterPath(book, index + 1), { t: translation })}
              onClick={close}
              className="chapter-cell"
            >
              {index + 1}
            </Link>
          </li>
        ))}
      </ol>
      {(["OT", "NT"] as const).map((testament) => (
        <section key={testament} className="font-sans">
          <h3 className="meta mt-4 uppercase tracking-wide">
            {testament === "OT" ? "Old Testament" : "New Testament"}
          </h3>
          <ul className="book-list">
            {books
              .filter((b) => b.testament === testament)
              .map((b) => (
                <li key={b.id}>
                  <button
                    type="button"
                    className="book-cell"
                    aria-current={b.id === book.id ? "true" : undefined}
                    onClick={() => setChosen(b)}
                  >
                    {b.name}
                  </button>
                </li>
              ))}
          </ul>
        </section>
      ))}
    </Dialog>
  );
}
