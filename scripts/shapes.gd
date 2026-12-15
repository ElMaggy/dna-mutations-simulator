class_name Shapes
extends RefCounted
## Kleine Helfer zum Bauen von 3D-Formen, die mehrere Skripte brauchen.


## Mattes, leicht glänzendes Material in einer Farbe.
static func solid(color: Color, glow: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.4
	material.metallic = 0.1
	if glow > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = glow
	return material


## Durchscheinendes Material, zum Beispiel für Enzyme, durch die man die
## DNA noch sehen soll.
static func glass(color: Color, alpha: float = 0.16) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color.r, color.g, color.b, alpha)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.roughness = 0.25
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 0.35
	# Nur die Vorderseite zeichnen und nicht in den Tiefenpuffer schreiben:
	# So bleibt gut sichtbar, was im Enzym steckt.
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return material


static func sphere_mesh(radius: float, segments: int = 24) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = segments
	mesh.rings = segments / 2
	return mesh


## Zylinder mit Höhe 1. Mit cylinder_between() wird er zwischen zwei
## Punkte gelegt und passend gestreckt.
static func unit_cylinder(radius: float, segments: int = 12) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = 1.0
	mesh.radial_segments = segments
	mesh.rings = 1
	return mesh


static func sphere(parent: Node3D, at: Vector3, mesh: Mesh, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	parent.add_child(instance)
	return instance


## Legt einen Zylinder der Höhe 1 zwischen zwei Punkte.
static func cylinder_between(parent: Node3D, from: Vector3, to: Vector3, mesh: Mesh, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	var direction := to - from
	var length := maxf(direction.length(), 0.0001)
	var y_axis := direction / length
	var helper := Vector3.RIGHT if absf(y_axis.dot(Vector3.RIGHT)) < 0.99 else Vector3.FORWARD
	var x_axis := helper.cross(y_axis).normalized()
	var z_axis := x_axis.cross(y_axis)
	instance.transform = Transform3D(Basis(x_axis, y_axis * length, z_axis), (from + to) * 0.5)
	parent.add_child(instance)
	return instance


## Beschriftung, die sich immer zur Kamera dreht.
static func label(parent: Node3D, at: Vector3, text: String, color: Color = Color.WHITE, font_size: int = 64, pixel_size: float = 0.004) -> Label3D:
	var node := Label3D.new()
	node.text = text
	node.font_size = font_size
	node.pixel_size = pixel_size
	node.outline_size = font_size / 4
	node.modulate = color
	node.outline_modulate = Color(0.02, 0.03, 0.06)
	node.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	node.position = at
	parent.add_child(node)
	return node
