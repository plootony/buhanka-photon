# Текстуры агрегатов и салона

Скачаны с [Poly Haven](https://polyhaven.com), лицензия CC0: можно использовать, менять и продавать, автора указывать не нужно.
Из них `tools/build_units.py` запекает общую текстуру агрегатов, а `tools/build_cabin.py` — салона.

- `rust_coarse_01.jpg` — https://polyhaven.com/a/rust_coarse_01
- `rusty_metal_04.jpg` — https://polyhaven.com/a/rusty_metal_04
- `rusty_metal_sheet.jpg` — https://polyhaven.com/a/rusty_metal_sheet
- `green_metal_rust.jpg` — https://polyhaven.com/a/green_metal_rust
- `quatrefoil_jacquard_fabric.jpg` — вставка сидений, https://polyhaven.com/a/quatrefoil_jacquard_fabric
- `poly_wool_herringbone.jpg` — обивка сидений, https://polyhaven.com/a/poly_wool_herringbone
- `fabric_leather_02.jpg` — чёрный пластик и резина, https://polyhaven.com/a/fabric_leather_02
- `dirty_carpet.jpg` — войлок кожуха мотора, https://polyhaven.com/a/dirty_carpet

Сделаны здесь:
- `felt.jpg` — `dirty_carpet.jpg` без цвета, его делает `tools/make_cabin_face.py`;
- `cabin_face.png` — шкала щитка, горящие лампы, магнитола, значки клавиш; рисует `tools/make_cabin_face.py` (шрифт Liberation Sans).
- `trim_*.png` — рисунки кожи, ткани, вставки и резины с нормалями, палитра гладких деталей, значки рычагов и схема передач;
  рисует `tools/make_trim_face.py`, берёт `tools/cabin_trim.py`.
- `tire.png`, `tire_n.png`, `tire_s.png` — рисунок шины 225/75R16 с нормалями (full) и лёгкий (potato); рисует `tools/make_tire.py`
  (шрифт Liberation Sans), берёт `tools/build_body.py`.
- `tail.png`, `tail_n.png`, `tail_s.png`, `tail_in.png` — стекло заднего фонаря с нормалями (full), лёгкое (potato) и дно за стеклом;
  рисует `tools/make_tail.py`, берёт `tools/build_body.py`.
- `reverse.png`, `reverse_n.png`, `reverse_s.png`, `reverse_in.png` — стекло фонаря заднего хода с нормалями (full), лёгкое (potato) и отражатель
  за ним; `number.png`, `number_n.png` — стекло подсветки номера; рисует `tools/make_reverse.py`, берёт `tools/build_body.py`.
