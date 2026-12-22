"""Run with blender -b -t 4 --python-exit-code 1 -P render_doom.py"""
import bpy as b
from math import sin, cos, pi
from pathlib import Path
from mathutils import Vector

root = Path(__file__).resolve().parent / 'Resources'
out = root / 'Ultimate'
out.mkdir(exist_ok=True)
b.ops.wm.read_factory_settings(use_empty=True)
s = b.context.scene
s.render.engine = 'CYCLES'
s.cycles.samples = 32
s.cycles.use_denoising = False
s.render.film_transparent = True
s.render.resolution_x = s.render.resolution_y = 224
s.render.resolution_percentage = 100
s.view_settings.view_transform = 'Standard'
b.ops.object.camera_add(location=(0,0,12))
s.camera = b.context.object
s.camera.data.type = 'ORTHO'
s.camera.data.ortho_scale = 5
s.world = b.data.worlds.new('Studio')
s.world.color = (.28,.29,.32)

def material(name, color, metal=0):
    m = b.data.materials.new(name)
    m.use_nodes = True
    node = m.node_tree.nodes.get('Principled BSDF')
    node.inputs['Base Color'].default_value = (*color,1)
    node.inputs['Metallic'].default_value = metal
    node.inputs['Roughness'].default_value = .36
    return m

steel = material('Steel', (.31,.28,.27), .8)
gold = material('Gold', (.82,.42,.09), .8)
green = material('Cloak', (.015,.083,.033))
black = material('Leather', (.025,.025,.022))
def ball(mat, pos, scale):
    b.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=14, location=pos)
    obj = b.context.object
    obj.scale = scale
    obj.data.materials.append(mat)
    b.ops.object.shade_smooth()
    return obj

def light(pos, color, power):
    b.ops.object.light_add(type='AREA', location=pos)
    obj = b.context.object
    obj.rotation_euler = (-Vector(pos)).to_track_quat('-Z','Y').to_euler()
    obj.data.energy = power
    obj.data.color = color
    obj.data.size = 4
    return obj

light((-4,5,5),(1,.95,.86),470)
light((4,2,-2),(.45,1,.72),530)
glow = light((0,-1,3),(1,.64,.19),0)

# Project the original hood and mask onto a curved shell.
def grid(name, nx, ny, mat, position):
    mesh = b.data.meshes.new(name)
    faces = [(i,i+1,i+nx+1,i+nx) for i in range(nx*(ny-1)) if i%nx != nx-1]
    coords = [(i/(nx-1),j/(ny-1)) for j in range(ny) for i in range(nx)]
    mesh.from_pydata([position(u,v) for u,v in coords], [], faces)
    mesh.materials.append(mat)
    obj = b.data.objects.new(name,mesh)
    s.collection.objects.link(obj)
    return obj,coords

mask = material('Doom',(.1,.1,.1))
nodes = mask.node_tree.nodes
tex = nodes.new('ShaderNodeTexImage')
tex.image = b.data.images.load(str(root/'Doom.png'))
bs = nodes.get('Principled BSDF')
for src,dst in [('Color','Base Color'),('Color','Emission Color'),('Alpha','Alpha')]:
    mask.node_tree.links.new(tex.outputs[src],bs.inputs[dst])
bs.inputs['Emission Strength'].default_value = .45
bs.inputs['Specular IOR Level'].default_value = 0
head,uv = grid('Hood',33,21,mask,lambda u,v: ((u-.5)*2.96,(v-.5)*2.2,.45-1.5*(u-.5)**2))
layer = head.data.uv_layers.new()
for loop in head.data.loops:
    u,v = uv[loop.vertex_index]
    layer.data[loop.index].uv = ((76+296*u)/1254,1-(230-220*v)/1254)

cape,cloth = grid('Cape',41,21,green,lambda u,v:(u,v,0))
body = ball(green,(0,-.95,0),(.86,.96,.48))
ball(black,(0,-1.32,.33),(.82,.14,.26))
ball(gold,(0,-1.32,.6),(.16,.13,.04))
for i in range(11):
    x = (i-5)*.10
    ball(gold,(x,-.77+.44*x*x,.63),(.068,.048,.045))
arms = []
for side in [-1,1]:
    ball(gold,(side*.52,-.61,.63),(.18,.18,.08))
    ball(steel,(side*.55,-1.82,0),(.25,.46,.32))
    ball(steel,(side*.61,-2.14,.13),(.35,.18,.45))
    arms.append([ball(steel,(0,0,0),(r,r,r)) for r in [.18,.19,.20,.21,.24]])

def smooth(x):
    x = min(1,max(0,x))
    return x*x*(3-2*x)

for i in range(63):
    t = i/12
    charge = smooth(t/2.5)
    fire = smooth((t-2.3)/.2)*(1-smooth((t-4)/.35))
    tired = sin(pi*smooth((t-4.1)/1.1))
    power = smooth(t/.7)*(1-smooth((t-4)/.35))
    glow.data.energy = 65*power*(charge+.3*sin(t*17)**2)
    head.location = (.17*fire,.60-.15*power+.08*fire-.32*tired,.55)
    head.rotation_euler = (.22*tired,-.32*fire,.09*tired+.023*power*sin(29*t))
    for vertex,(u,v) in zip(cape.data.vertices,cloth):
        wave = sin(19*u+6*v-10*t)
        width = .74+(1-v)*(.85+.58*power)
        vertex.co = ((2*u-1)*width-.26*fire*(1-v), -2.22+1.83*v+(1-v)*(.55*power+.14*wave),-.72+.16*sin(32*u+wave))
    cape.data.update()
    for side,arm in zip([-1,1],arms):
        shoulder = Vector((.70*side,-.81,.25))
        fist = Vector((side*(.85-.55*power-.16*fire)+.95*fire,-1.48+.50*power+.31*fire,.5+.76*power))
        for k,part in enumerate(arm):
            part.location = shoulder.lerp(fist,k/4)+Vector((side*.14,-.15,0))*sin(pi*k/4)
    s.render.filepath = str(out/f'{i:02}.png')
    b.ops.render.render(write_still=True)
