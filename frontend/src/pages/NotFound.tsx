import type { NotFoundPageProps } from "../arvo.gen";

export default function NotFound({ title, message }: NotFoundPageProps) {
  return (
    <main className="ssr-main">
      <h1 className="text-2xl">{title}</h1>
      <p>{message}</p>
      <p>
        <a href="/romans/1">Open Romans 1</a>
      </p>
    </main>
  );
}
