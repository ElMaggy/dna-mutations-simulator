class_name MeshAssembler
extends RefCounted
## Setzt mehrere Formen zu einem einzigen Mesh zusammen. Jede Form bekommt
## ihre Farbe als Vertex-Farbe. So braucht ein ganzes Nukleotid nur einen
## Zeichenaufruf statt fünf, das hält auch lange Sequenzen im Browser flüssig.

var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()


## Fügt ein fertiges Mesh hinzu, verschoben, gedreht und gestreckt durch
## transform und eingefärbt mit color.
func add_mesh(mesh: Mesh, transform: Transform3D, color: Color) -> void:
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var offset := _vertices.size()
	# Normalen brauchen bei ungleichmäßiger Streckung eine eigene Umrechnung.
	var normal_basis := transform.basis.inverse().transposed()
	for index in vertices.size():
		_vertices.append(transform * vertices[index])
		_normals.append((normal_basis * normals[index]).normalized())
		_colors.append(color)
	for index in indices:
		_indices.append(offset + index)


## Fügt einen Schlauch entlang einer Kurve hinzu. points sind die Punkte
## der Mittellinie, normals und binormals spannen an jedem Punkt den
## Querschnitt auf.
func add_tube(points: PackedVector3Array, normals: PackedVector3Array, binormals: PackedVector3Array, radius: float, sides: int, color: Color) -> void:
	var offset := _vertices.size()
	for ring in points.size():
		for side in sides:
			var angle := TAU * side / sides
			var outward := normals[ring] * cos(angle) + binormals[ring] * sin(angle)
			_vertices.append(points[ring] + outward * radius)
			_normals.append(outward)
			_colors.append(color)
	for ring in points.size() - 1:
		for side in sides:
			var next_side := (side + 1) % sides
			var a := offset + ring * sides + side
			var b := offset + ring * sides + next_side
			var c := offset + (ring + 1) * sides + side
			var d := offset + (ring + 1) * sides + next_side
			_add_outward_triangle(a, c, b)
			_add_outward_triangle(b, c, d)


## Godot zeichnet Dreiecke, deren Ecken von außen gesehen im Uhrzeigersinn
## liegen. Die Funktion dreht die Reihenfolge, falls sie nicht passt.
func _add_outward_triangle(a: int, b: int, c: int) -> void:
	var face_normal := (_vertices[b] - _vertices[a]).cross(_vertices[c] - _vertices[a])
	if face_normal.dot(_normals[a]) > 0.0:
		_indices.append_array([a, c, b])
	else:
		_indices.append_array([a, b, c])


func is_empty() -> bool:
	return _vertices.is_empty()


func build() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Material, das die Vertex-Farben zeigt und leicht nachleuchten lässt.
static func material(glow: float = 0.2) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;

uniform float glow = 0.2;
uniform float roughness = 0.36;
uniform float rim = 0.22;

void vertex() {
	// Die Farben sind als sRGB angegeben, gerechnet wird linear.
	COLOR.rgb = mix(
		pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)),
		COLOR.rgb / 12.92,
		lessThan(COLOR.rgb, vec3(0.04045)));
}

void fragment() {
	ALBEDO = COLOR.rgb;
	EMISSION = COLOR.rgb * glow;
	ROUGHNESS = roughness;
	METALLIC = 0.05;
	RIM = rim;
	RIM_TINT = 0.5;
}
"""
	var result := ShaderMaterial.new()
	result.shader = shader
	result.set_shader_parameter("glow", glow)
	return result
