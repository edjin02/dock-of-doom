"""blender -b -t 4 --python-exit-code 1 -P render_magic.py"""
import bpy
from math import cos, sin, tau
from pathlib import Path

out = Path(__file__).resolve().parent / "Resources" / "Ultimate"
out.mkdir(exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = 'CYCLES'
scene.cycles.samples = 12
scene.cycles.use_denoising = False
scene.render.film_transparent = True
scene.render.resolution_percentage = 100
scene.view_settings.view_transform = 'Standard'
bpy.ops.object.camera_add(location=(0, 0, 6))
scene.camera = bpy.context.object
scene.camera.data.type = 'ORTHO'
scene.camera.data.ortho_scale = 2.2


def render(name, size):
    scene.render.resolution_x = scene.render.resolution_y = size
    scene.render.filepath = str(out / (name + ".png"))
    bpy.ops.render.render(write_still=True)


def light(name, color):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    glow = nodes.new("ShaderNodeEmission")
    glow.inputs[0].default_value = (*color, 1)
    mat.node_tree.links.new(glow.outputs[0], nodes.get("Material Output").inputs[0])
    return mat


jade = light("Jade", (.025, 1, .42))
gold = light("Amber", (1, .54, .06))
ice = light("Starlight", (.84, 1, .94))


def strand(mat, width, paths):
    curve = bpy.data.curves.new(mat.name, 'CURVE')
    curve.dimensions = '3D'
    curve.bevel_depth = width
    curve.bevel_resolution = 2
    curve.materials.append(mat)
    for path in paths:
        spline = curve.splines.new('POLY')
        spline.points.add(len(path)-1)
        for p, xyz in zip(spline.points, path):
            p.co = (*xyz, 1)
    obj = bpy.data.objects.new(mat.name, curve)
    scene.collection.objects.link(obj)
    return obj


def polar(r, a):
    return (r*cos(a), r*sin(a), 0)


strand(jade, .009, [[polar(r, tau*i/160) for i in range(161)] for r in (.68, .89)])
strand(gold, .006, [[polar(r, tau*i/160) for i in range(161)] for r in (.72, .93)])
strand(ice, .008, [[polar(r, tau*i/12+a) for r,a in
                    [(.78, -.09), (.83, 0), (.78, .09), (.74, 0), (.83, 0)]]
                   for i in range(12)])
strand(gold, .012, [[polar(r, tau*i/6+a) for r,a in
                     [(.66, 0), (.89, .045), (1.04, 0), (.89, -.045), (.66, 0)]]
                    for i in range(6)])
strand(jade, .007, [[polar(.68, tau*i/3+offset) for i in range(4)] for offset in (0,tau/6)])
render("seal", 320)
for obj in list(scene.objects):
    if obj.type == 'CURVE':
        obj.hide_render = True

# Interleaved filaments orbit a hot core on three inclined axes.
bpy.ops.mesh.primitive_uv_sphere_add(radius=.39)
core = bpy.context.object
core.data.materials.append(ice)
orbits = []
for j in range(6):
    path = []
    for i in range(121):
        a = tau*i/120
        r = .55+.055*j+.06*sin(3*a+j)
        path.append((r*cos(a), r*sin(a), .13*sin(4*a)))
    orbits.append(strand([gold, jade, ice][j%3], .046-.005*j, [path]))
for frame in range(24):
    phase = tau*frame/24
    core.scale = (1+.11*sin(3*phase),)*3
    for j, obj in enumerate(orbits):
        obj.rotation_euler = (.9+.38*sin(phase+j), j*.65, phase*(-1)**j+j)
    render(f"orb{frame:02}", 128)


def clear_effect():
    for obj in list(scene.objects):
        if obj.type != 'CAMERA':
            bpy.data.objects.remove(obj, do_unlink=True)


# The dual of a subdivided icosahedron gives a shell of mostly hexagonal cells.
from math import atan2
from mathutils import Quaternion
from random import Random

clear_effect()
bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2, radius=.98)
sphere = bpy.context.object
cells = []
for vertex in sphere.data.vertices:
    normal = vertex.co.normalized()
    tangent = normal.orthogonal().normalized()
    across = normal.cross(tangent)
    points = [face.center.normalized()*.98 for face in sphere.data.polygons
              if vertex.index in face.vertices]
    points.sort(key=lambda p: atan2(p.dot(across), p.dot(tangent)))
    cells.append(points + points[:1])
sphere.hide_render = True
shell = strand(jade, .009, cells)
strand(ice, .016, [[polar(.98, tau*i/128) for i in range(129)]])
for i in range(24):
    shell.rotation_mode = "QUATERNION"
    shell.rotation_quaternion = Quaternion((1,0,0), .44) @ Quaternion((0,0,1), tau*i/120)
    render(f"ward{i:02}", 192)

# Three tilted spirals carry sparks from the floor towards the cape.
clear_effect()
coils = []
for j, mat in enumerate([jade, ice, gold]):
    path = []
    for i in range(101):
        u = i/100
        a = tau*(u*.78+j/3)
        r = .94-.3*u
        path.append((r*cos(a), -.78+1.43*u+.17*r*sin(a), r*sin(a)))
    coil = strand(mat, .022, [path])
    for i, point in enumerate(coil.data.splines[0].points):
        point.radius = sin(i*tau/200)**.6
    coils.append(coil)
for i in range(24):
    for coil in coils:
        coil.rotation_euler.y = tau*i/24
    render(f"lift{i:02}", 160)

# Branching discharges have a separate white core and green outer arc.
rng = Random(93)
for i in range(16):
    clear_effect()
    paths = []
    for side in (-1, 1):
        trunk = [(0, 0, 0)]
        for k in range(1, 14):
            u = k/13
            trunk.append((side*(u*.97+rng.uniform(-.04,.04)),
                          .52*u+sin(u*8+i)*.09+rng.uniform(-.13,.13), 0))
        paths.append(trunk)
        for k in (4, 7, 9):
            x, y, _ = trunk[k]
            branch = [trunk[k]]
            sign = rng.choice([-1, 1])
            for _ in range(5):
                x += side*rng.uniform(-.025,.06)
                y += sign*rng.uniform(.025,.108)
                branch.append((x, y, 0))
            paths.append(branch)
    strand(jade, .024, paths)
    strand(ice, .011, [[(x,y,.04) for x,y,_ in p] for p in paths])
    render(f"storm{i:02}", 224)

# Gilded sunburst behind the throne, with floating cut emeralds.
clear_effect()
strand(gold, .011, [[polar(r, tau*i/144) for i in range(145)] for r in (.71,.76)])
for j in range(24):
    a = tau*j/24
    strand(gold if j%2 == 0 else jade, .009,
           [[polar(r,a+da) for r,da in [(.71,-.083), (1 if j%2 == 0 else .86,0), (.71,.083)]]])
render("sunburst", 288)
clear_effect()
for j in range(8):
    a = tau*j/8
    b = tau*(j+1)/8
    strand(gold if j%2 else ice, .025,
           [[polar(.57,a), polar(.57,b)], [polar(.57,a), (0,0,.61)]])
bpy.ops.mesh.primitive_cone_add(vertices=8, radius1=.56, radius2=0, depth=.6)
bpy.context.object.data.materials.append(jade)
render("emerald", 96)
