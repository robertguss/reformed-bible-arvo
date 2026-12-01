import { createContext, useContext } from "react";
import { type View, withQuery } from "../lib/books";

const ViewContext = createContext<View>({});

export const ViewProvider = ViewContext.Provider;

export function useLink(): (path: string, extra?: View) => string {
  const view = useContext(ViewContext);
  return (path, extra) => withQuery(path, { ...view, ...extra });
}
