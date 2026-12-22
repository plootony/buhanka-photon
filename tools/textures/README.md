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
- `cabin_face.png` — шкала спидометра, магнитола, клавиши, значок руля; рисует `tools/make_cabin_face.py` (шрифт DejaVu).
