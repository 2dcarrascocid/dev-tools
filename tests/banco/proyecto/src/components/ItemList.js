// Componente de presentación: lista de ítems.
import { useEffect, useState } from 'react';

export function ItemList() {
  const [items, setItems] = useState([]);
  useEffect(() => {
    fetch('/items').then((r) => r.json()).then((j) => setItems(j.data));
  }, []);
  return <ul>{items.map((i) => <li key={i.id}>{i.name}</li>)}</ul>;
}
