extends RefCounted
## Уменьшенные копии вырезанной текстуры. На каждой подгоняем прозрачность, чтобы доля видимых точек осталась как у полной:
## иначе вдали хвоя и ветки тают.

const CUT := 110 ## Порог видимости в шейдерах — 0.43


static func make(img: Image) -> Image:
	var all := img.get_data()
	var want := _cover(_histogram(all), 1.0)
	var small := img.duplicate() as Image
	var size := img.get_size()
	while size.x > 1 or size.y > 1:
		size = Vector2i(maxi(size.x >> 1, 1), maxi(size.y >> 1, 1))
		small.resize(size.x, size.y, Image.INTERPOLATE_BILINEAR)
		var data := small.get_data()
		var hist := _histogram(data)
		var lo := 0.5
		var hi := 8.0
		for _k in 12:
			var mid := (lo + hi) * 0.5
			if _cover(hist, mid) < want:
				lo = mid
			else:
				hi = mid
		for i in range(3, data.size(), 4):
			if data[i] > 0:
				data[i] = mini(int(data[i] * hi), 255)
		all.append_array(data)
	return Image.create_from_data(img.get_width(), img.get_height(), true, Image.FORMAT_RGBA8, all)


static func _histogram(data: PackedByteArray) -> PackedInt32Array:
	var hist := PackedInt32Array()
	hist.resize(256)
	for i in range(3, data.size(), 4):
		hist[data[i]] += 1
	return hist


static func _cover(hist: PackedInt32Array, gain: float) -> float:
	var n := 0
	var all := 0
	for i in 256:
		all += hist[i]
		if i * gain > CUT:
			n += hist[i]
	return float(n) / all
