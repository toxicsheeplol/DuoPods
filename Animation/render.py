"""Model and render the DuoPods case from geometry, in Blender 5.2 LTS.

Run with bpy 5.2.6. Each frame is independent for resumable builds. The camera
looks along +Y. One Blender unit represents a centimetre on the case.
"""
import argparse
import math
import sys
from pathlib import Path
import bpy
import bmesh
from mathutils import Vector
from math import sin, cos, pi, radians, sqrt, copysign

args = argparse.ArgumentParser()
args.add_argument("--out", type=Path, default=Path("frames"))
args.add_argument("--frames", type=int, nargs="+")
sequence = args.add_mutually_exclusive_group()
sequence.add_argument("--closing", action="store_true", help="Render the separate 36-frame close.")
sequence.add_argument("--lift", action="store_true", help="Lift each bud out of its socket over 48 frames.")
sequence.add_argument("--apart", action="store_true", help="Close the empty case with both buds outside.")
args.add_argument("--samples", type=int, default=48)
args.add_argument("--size", type=int, default=600)
args.add_argument("--metal", action="store_true")
args.add_argument("--skip", action="store_true")
args.add_argument("--scene", action="store_true")
opt = args.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else sys.argv[1:])
wide = opt.lift or opt.apart
length = 48 if opt.lift else 36 if opt.closing or opt.apart else 90
if opt.frames is None: opt.frames = range(length)
if any(n < 0 or n >= length for n in opt.frames):
    args.error(f"Choose frames between 0 and {length-1}")
opt.out.mkdir(exist_ok=True, parents=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.engine = 'CYCLES'
sc.render.resolution_percentage = 100
sc.render.resolution_y = opt.size
sc.render.resolution_x = opt.size * (2 if wide else 1)
sc.render.image_settings.file_format = 'PNG'
sc.render.image_settings.color_mode = 'RGBA'
sc.render.image_settings.color_depth = '8'
sc.render.image_settings.compression = 35
sc.render.film_transparent = True
sc.render.use_persistent_data = True
sc.render.fps = 60
sc.render.use_stamp = False
sc.cycles.samples = opt.samples
sc.cycles.use_denoising = True
sc.cycles.use_adaptive_sampling = False
sc.cycles.max_bounces = 5
sc.cycles.diffuse_bounces = 2
sc.cycles.glossy_bounces = 3
sc.cycles.sample_clamp_indirect = 4
sc.cycles.seed = 4
sc.render.dither_intensity = 0.0
if opt.metal:
    prefs = bpy.context.preferences.addons["cycles"].preferences
    prefs.compute_device_type = 'METAL'
    for dev in prefs.get_devices_for_type('METAL'):
        dev.use = dev.type == 'METAL'
    sc.cycles.device = 'GPU'
sc.view_settings.view_transform = 'AgX'
sc.view_settings.look = 'AgX - High Contrast'
sc.view_settings.exposure = .44
sc.world = bpy.data.worlds.new("Soft studio")
env_node = sc.world.node_tree.nodes.get('Background')
env_node.inputs['Color'].default_value = (.78,.82,1.,1.)
env_node.inputs['Strength'].default_value = .205

def plastic(name, color, rough=.23, metal=0, clear=0):
    m = bpy.data.materials.new(name)
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs['Base Color'].default_value = (*color, 1)
    b.inputs['Roughness'].default_value = rough
    b.inputs['Metallic'].default_value = metal
    b.inputs['Coat Weight'].default_value = clear
    b.inputs['Coat Roughness'].default_value = .11
    return m

resin = plastic("Glazed porcelain white", (.86,.87,.92),.083,0,.62)
interior = plastic("Case lining", (.60,.614,.66),.198,0,.28)
shelf = plastic("Snow rim", (.88,.9,.95),.27,0,.2)
silicone = plastic("Matte silicone", (.785,.79,.84),.43)
pearl = plastic("Polished pods", (.968,.971,1.),.082,0,.74)
vent = plastic("Fine charcoal mesh", (.009,.009,.011),.61,.71)
black = plastic("Gloss black edge", (.002,.003,.004),.44,.74,.01)
sensor = plastic("Optical sensor", (.002,.003,.004),.5,.74,.01)
silver = plastic("Satin metal",(.45,.456,.48),.43,.5)
grey = plastic("Pale inset",(.27,.29,.32),.34)
seam = plastic("Gasket", (.061,.062,.074),.33)
glint = plastic("Perforation", (.046,.048,.052),.38,.36)

def node(name, parent=None, loc=(0,0,0)):
    obj=bpy.data.objects.new(name, None)
    sc.collection.objects.link(obj)
    obj.parent=parent
    obj.location=loc
    return obj

def surface(name,verts,faces,materials,parent,indices=None,closed=True):
    geo=bpy.data.meshes.new(name)
    geo.from_pydata(verts,[],faces)
    geo.update()
    for mat in materials: geo.materials.append(mat)
    if indices:
        for f,i in zip(geo.polygons,indices): f.material_index=i
    if closed:
        bm=bmesh.new()
        bm.from_mesh(geo)
        bmesh.ops.remove_doubles(bm,verts=bm.verts[:],dist=.00001)
        bmesh.ops.recalc_face_normals(bm,faces=bm.faces[:])
        bm.to_mesh(geo)
        bm.free()
    for face in geo.polygons: face.use_smooth=True
    obj=bpy.data.objects.new(name,geo)
    sc.collection.objects.link(obj)
    obj.parent=parent
    return obj

def ellipsoid(name,center,scales,mat,parent,angles=(0,0,0)):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=64,ring_count=36,radius=1)
    obj=bpy.context.object
    obj.name=name
    obj.parent=parent
    obj.location=center
    obj.scale=scales
    obj.rotation_euler=angles
    obj.data.materials.append(mat)
    for p in obj.data.polygons: p.use_smooth=True
    return obj

def rounded(name,center,scales,radius,mat,parent):
    bpy.ops.mesh.primitive_cube_add(size=2)
    obj=bpy.context.object
    obj.name=name
    obj.scale=scales
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    obj.parent=parent
    obj.location=center
    obj.data.materials.append(mat)
    bev=obj.modifiers.new('Corner polish','BEVEL')
    bev.segments=8
    bev.width=radius
    obj.modifiers.new('Normals','WEIGHTED_NORMAL')
    return obj

def signed(v,k):
    return copysign(abs(v)**k,v)

def shell(name,top,parent):
    # Lofts make both sockets part of the continuous moulded surface.
    v=[]; f=[]; tags=[]
    def ring(xyz):
        first=len(v)
        v.extend(xyz)
        return list(range(first,len(v)))
    def face(pts,mat):
        f.append(pts);tags.append(mat)
    def join(a,b,mat,wrap=False):
        for j in range(len(a) if wrap else len(a)-1):
            k=(j+1)%len(a)
            face((a[j],a[k],b[k],b[j]),mat)
    half=96
    across=32
    # Front lip relief keeps the parting line visible while the lid is closed.
    def arc(x,y,z,notch=0):
        points=[]
        radius=min(1.155,x*.94)
        for i in range(half+1):
            a=pi*(i/half-.5)
            if abs(a)<pi/4:
                px=x-radius+radius*cos(a*2)
                py=y*.974*sin(a*2)
            else:
                q=2-abs(a)*4/pi
                px=(x-radius)*q
                py=copysign(y*(1-.026*q*q),a)
            r=max(0,min(1,(1.39-px)*5)) if py<0 else 0
            points.append((px,py,z-notch*(.5-.5*cos(r*pi))))
        return points
    d=1 if top else -1
    height=1.50 if top else 2.93
    curve=1.29 if top else 1.478
    profile=[]
    for j in range(29):
        a=pi/2*(1-j/28)
        x=2.985-1.425*(1-cos(a))
        y=1.074*(max(0.,cos(a))**.81)
        h=height-curve+curve*sin(a)
        profile.append((x,y,d*h,0))
    if not top:
        profile += [(3.001,1.091,-1.03,0),(3.001,1.091,-.48,0),(2.998,1.089,-.24,0)]
    profile += [(2.996,1.086,d*.14,0),(2.996,1.086,d*.071,0 if top else .027),
                (2.991,1.081,d*.039,0 if top else .068),(2.978,1.068,d*.019,0 if top else .095),
                (2.956,1.046,d*.012,0 if top else .1),(2.905,.995,d*.011,0 if top else .042),
                (2.871,.961,d*.011,0)]
    for sign in (-1,1):
        previous=None
        for j,values in enumerate(profile):
            outer=ring([(sign*x,y,z) for x,y,z in arc(*values)])
            if previous is not None: join(previous,outer,0 if j<len(profile)-2 else 1)
            previous=outer
        mid = ring([(0,.961*(1-2*i/across),d*.011) for i in range(1,across)])
        previous=previous+mid
        for j,(scale,depth) in enumerate([(1.008,.011),(1,.016),(.99,.035),(.981,.063),(.976,.096)] +
                [(.976*cos(pi*k/42)**.86,.096+(1.211 if top else 1.34)*sin(pi*k/42)) for k in range(1,22)]):
            loop=[]
            for i in range(half+across):
                a=(i/half-.5)*pi*1.50 if i<=half else pi*(.75+.5*(i-half)/across)
                x=1.416+1.31*scale*signed(cos(a),.83)
                y=.892*scale*signed(sin(a),.89)
                loop.append((sign*x,y,d*depth))
            current=ring(loop)
            join(previous,current,1 if j<3 else 2,True)
            previous=current
    return surface(name,v,f,[resin,shelf,interior],parent,tags)

rig=node("Case presentation")
lid_hinge=node("Hinge axis",rig,(0,1.025,0))
lid=node("Cover",lid_hinge,(0,-1.025,0))
shell("Earbud cradle",False,rig)
shell("Recessed lid",True,lid)
rounded("Anodized hinge",(0,1.012,-.11),(1.01,.066,.148),.059,silver,rig)
rounded("Hinge joint",(0,.974,.009),(.968,.059,.083),.045,silver,lid)
rounded('Satin hinge band',(0,.834,.11),(.812,.089,.115),.052,silver,lid)
ellipsoid("Status lens bezel",(0,-1.085,-.673),(.061,.014,.061),grey,rig)
ellipsoid("Frosted indicator",(0,-1.097,-.673),(.049,.007,.049),grey,rig)

def nozzle(parent):
    # A hollow silicone ear tip with an actual bore and rounded edge.
    prof = [(.63,.425),(.69,.474),(.738,.498),(.754,.537),(.764,.579),
            (.78,.608),(.806,.625),(.859,.632),(.98,.619),(1.117,.568),
            (1.225,.48),(1.302,.39),(1.344,.31),(1.353,.24),(1.337,.20),
            (1.205,.192),(1.055,.199),(.750,.20),(.63,.228)]
    v=[]; f=[]
    for i,(x,r) in enumerate(prof):
        for j in range(64):
            a=2*pi*j/64
            v.append((x,cos(a)*r,sin(a)*r*.96))
            k=(j+1)%64
            m=i*64;b=((i+1)%len(prof))*64
            f.append((m+j,m+k,b+k,b+j))
    surface("Soft silicone ear tip",v,f,[silicone],parent)
    ellipsoid("Acoustic mesh",(.894,0,0),(.04,.21,.21),vent,parent)

def opening(parent,name,center,normal_axis,half,rad,tilt,mat,lip,grill=False):
    # Follow the shell's curvature along both tangents for the inset detail.
    a,b,c=.928,.791,.858
    def point(u,v,h):
        lat=normal_axis+v*cos(tilt)-u*sin(tilt)
        x=center+u*cos(tilt)+v*sin(tilt)
        k=sqrt(max(.002,1-(x/a)**2))
        return (x,-(b+h)*cos(lat)*k,(c+h)*sin(lat)*k)
    v=[]; f=[]; tags=[]
    # Slice the two rounded ends as well as the centre so no chord cuts
    # through the convex shell when the earbud rotates.
    xs=[-half-rad*cos(pi*i/20) for i in range(10)]
    xs+=[half*(i/10-1) for i in range(21)]
    xs+=[half+rad*sin(pi*i/20) for i in range(1,11)]
    for i,x in enumerate(xs):
        span=sqrt(max(.0000001,rad*rad-max(0,abs(x)-half)**2))
        for j in range(13):
            y=(j/6-1)*span
            v.append(point(x,y,.012))
            if i and j:
                k=i*13+j
                f.append((k-14,k-1,k,k-13))
                tags.append(1 if i<=5 or i>=36 or j<3 or j>10 else 0)
    surface(name,v,f,[mat,lip],parent,tags,False)
    if grill:
        dots=[]; facets=[]
        for i in range(-2,3):
            for j in range(-9,10):
                u=j*.026 + (i%2)*.012; w=i*.026
                if max(abs(u)-half,0)**2 + w*w > (rad-.019)**2: continue
                facets.append(tuple(range(len(dots),len(dots)+6)))
                dots.extend([point(u+.008*cos(k*pi/3),w+.008*sin(k*pi/3),.015) for k in range(6)])
        surface("Mesh weave",dots,facets,[glint],parent,closed=False)

def stem(parent):
    # An oval stem with a continuous curved foot, a flush touch strip and
    # a recessed microphone. These details come into view during extraction.
    rings=[(-.41,.006,0),(-.49,.18,0),(-.6,.274,0),(-.715,.302,0),(-.86,.308,0),
           (-1.0,.307,0),(-1.90,.296,0),(-2.20,.292,0),(-2.26,.291,0),
           (-2.276,.289,0),(-2.284,.289,1),(-2.303,.288,1),(-2.346,.284,1),
           (-2.388,.261,1),(-2.413,.232,1),(-2.421,.176,1),(-2.421,.127,0),
           (-2.414,.108,0),(-2.402,.097,2),(-2.402,.002,2)]
    vertices=[]; faces=[]; parts=[]
    for i,(z,r,m) in enumerate(rings):
        for j in range(64):
            a=2*pi*j/64
            vertices.append((-.446+r*cos(a),.001+1.06*r*sin(a),z))
            if not i: continue
            k=i*64+j; q=i*64+(j+1)%64
            faces.append((k-64,q-64,q,k)); parts.append(m)
    surface("Polished stem and contacts",vertices,faces,[pearl,silver,black],parent,parts)
    ellipsoid("Touch sensor",(-.446,-.302,-1.47),(.092,.014,.389),resin,parent)
    ellipsoid("Stem vent",(-.446,-.306,-2.066),(.072,.011,.036),sensor,parent)

pods=[]
for side in (-1,1):
    pivot=node("Left" if side<0 else "Right",None if wide else rig)
    body=node("Local bud",pivot)
    body.scale.x=-side
    head=node("Tipped housing",body)
    head.rotation_euler.y=radians(26)
    head.rotation_euler.z=radians(-5)
    ellipsoid("Ceramic earbud",(0,0,0),(.928,.791,.858),pearl,head)
    nozzle(head)
    opening(head,"Upper vent",.021,.76,.226,.122,.11,vent,black,True)
    opening(head,"Infrared sensor",-.39,-.337,.054,.052,.334,sensor,black)
    ellipsoid("Stem transition",(-.402,.022,-.404),(.467,.481,.686),pearl,body,(0,-.08,0))
    if wide: stem(body)
    else:
        rounded("Stem",(-.446,.001,-1.421),(.298,.31,1.008),.29,pearl,body)
        rounded("Charging contacts",(-.446,.001,-2.28),(.294,.306,.141),.112,silver,body)
    pods.append((side,pivot))

def ease(t,start,end):
    t=min(1.,max(0.,(t-start)/(end-start)))
    return t*t*t*(t*(t*6-15)+10)

def opening(frame):
    # Short anticipation, opening, a light asymmetric flourish and a soft
    # settle. Identical battery notifications never restart this motion.
    t=frame/60
    main=ease(t,.06,.65)
    recoil=ease(t,.63,.89)
    lid_hinge.rotation_euler.x=-radians(main*108-5*recoil+1.5*ease(t,.87,1.115))
    rig.rotation_euler.z=radians(-15 + 18.4*ease(t,.01,.88) - 3.4*ease(t,.86,1.48))
    rig.location.z=.382*(1-ease(t,0,.7))
    for sign,p in pods:
        k=t if sign<0 else t-.037
        lift=ease(k,.38,.831)-ease(k,.866,1.41)
        twist=ease(k,.35,.814)-1.12*ease(k,.815,1.232)+.12*ease(k,1.226,1.445)
        p.location=(sign*(1.545+lift*.059),-.018-.033*lift,.427+.50*lift)
        p.rotation_euler=(radians(-1.5*lift),radians(sign*-3.2*lift),radians(sign*(5-30*twist)))

def extraction(frame):
    # Separate pivots and a fixed camera let either half play or reverse
    # independently. The stems tip toward the viewer to clear the front lip
    # before the pods travel outwards, then gently settle beside the case.
    if not frame: return
    t = frame / 47
    rise = ease(t,0,.344)
    side = ease(t,.32,.852)
    settle = ease(t,.805,1)
    lean = ease(t,.25,.443)
    turn = ease(t,.153,.326) - ease(t,.377,.57)
    glide = ease(t,.39,.887)
    for sign,p in pods:
        x = 1.545 + .081*rise + .395*turn + 3.143*side - .091*settle
        y = -.018 + .135*rise + .246*turn - 1.46*ease(t,.345,.58) + .98*glide
        z = .427 + 1.558*rise - .121*turn - 1.718*glide + .090*settle
        p.location = (sign*x,y,z)
        p.rotation_euler = (radians(-48*lean+45*glide),
                            radians(sign*(50.5*turn-5*rise-16*side+5*settle)),
                            radians(sign*(5-37*ease(t,.079,.62)+16*glide-2*settle)))

def hinge(frame):
    if not opt.closing and not opt.apart:
        opening(frame)
        return
    # Keep both buds seated. Start from exactly the resting open pose.
    # The lid picks up speed as the magnets meet. After contact the hinge
    # stays shut while the whole case settles, ready for the panel fade.
    opening(89)
    if frame == 0: return
    if frame == 35:
        opening(0)
        return
    t = frame / 60
    travel = min(1.0, t / .45)
    arc = travel**2.25
    closing = arc*(2-arc)
    lid_hinge.rotation_euler.x = -radians(104.5*(1-closing))
    rig.rotation_euler.z = radians(-15 * ease(t,0,.54))
    follow = ease(t,.044,.503)
    impact = ease(t,.36,.45) - ease(t,.45,.57)
    rig.location.z = .382*follow - .042*impact

def pose(frame):
    hinge(89 if opt.lift else frame)
    if wide: extraction(47 if opt.apart else frame)

cam_data=bpy.data.cameras.new("Product camera")
cam=bpy.data.objects.new("Camera",cam_data)
sc.collection.objects.link(cam)
sc.camera=cam
cam_data.type='ORTHO'
cam_data.ortho_scale=6.47 * (2 if wide else 1)
cam.location=(0,-21,3.015)
cam.rotation_euler=(Vector((0,0,-.241))-cam.location).to_track_quat('-Z','Y').to_euler()
def softbox(name,pos,w,h,power,tint,aim=(0,0,0)):
    light=bpy.data.lights.new(name,type='AREA')
    light.energy=power
    light.color=tint
    light.shape='RECTANGLE'
    light.size=w
    light.size_y=h
    obj=bpy.data.objects.new(name,light)
    sc.collection.objects.link(obj)
    obj.location=pos
    obj.rotation_euler=(Vector(aim)-obj.location).to_track_quat('-Z','Y').to_euler()
softbox("Left strip",(-7.65,-4.45,3.35),1.84,10.8,965,(.92,.957,1.))
softbox("Right strip",(8,-4.35,2.1),1.46,12.1,810,(.87,.926,1.))
softbox("Ceiling",(-1,-1.8,9),6,4.4,505,(1,.981,.956))
softbox("Reflected front",(2,-9,4.2),8,6,480,(.998,.99,1))
softbox("Rear catchlight",(-2,5.6,4.4),7,3,545,(.9,.94,1))
softbox("White bounce",(-.6,-5,-6),6,3,93,(.87,.906,1))
softbox("High edge",(-2.2,-4.9,5.75),3.7,1.21,165,(1.,.992,.98))
if opt.scene:
    sc.frame_start=1; sc.frame_end=length
    for frame in range(length):
        pose(frame)
        for obj in [rig,lid_hinge]+[p for _,p in pods]:
            for path in ["location","rotation_euler"]:
                obj.keyframe_insert(data_path=path,frame=frame+1)
    sc.frame_set(length)
    file_name=("DuoPods-Lift.blend" if opt.lift else "DuoPods-Apart.blend" if opt.apart
               else "DuoPods-Close.blend" if opt.closing else "DuoPods.blend")
    bpy.ops.wm.save_as_mainfile(filepath=str((opt.out/file_name).resolve()),compress=True)
for frame in opt.frames:
    dest=opt.out/f"{frame:03}.png"
    if opt.skip and dest.is_file(): continue
    if opt.scene: sc.frame_set(frame+1)
    else: pose(frame)
    sc.render.filepath=str(dest.resolve())
    bpy.ops.render.render(write_still=True)
    print("Saved",dest,flush=True)
