"""Rig the supplied A-pose in metres, fit the two hands, and bake the assault clips.

Coordinates after import are +X downrange, +Z to the wearer's right and +Y up.
Source texture buffers, UV islands and the triangle topology are retained.
"""
from math import pi, cos, sin, tau, acos
import json
import sys
from pathlib import Path
import struct
import numpy as np
from scipy.spatial.transform import Rotation

PROJECT = Path(__file__).resolve().parents[2]
SOURCE = PROJECT / 'data/forces/远征军/突击部队/source/model_source.glb'
DIR = PROJECT / 'assets/models/expedition_assault'
X,Y,Z = np.eye(3)
I = np.eye(3)
FINGERS = {}
PARENT = {}
S = {}


def unit(v):
    return v/np.maximum(np.linalg.norm(v,axis=-1,keepdims=True), 1.e-9)


def smooth(a,b,x):
    t = np.clip((x-a)/(b-a),0.,1.)
    return t*t*(3.-2.*t)


def rot(x=0.,y=0.,z=0.):
    return Rotation.from_euler("xyz",(x,y,z)).as_matrix()


def frame(f,u):
    x=unit(f)
    z=unit(np.cross(x,u))
    return np.column_stack((x,np.cross(z,x),z))


def bone(name,parent,pos):
    S[name]=np.array(pos,dtype=float)
    PARENT[name]=parent


bone('Root',None,(0,0,0))
bone('Hips','Root',(0,1.026,0))
bone('Chest','Hips',(0,1.213,0))
bone('Head','Chest',(-.016,1.633,0))
for side,s in (('L',-1),('R',1)):
    bone('Thigh'+side,'Hips',(.002,1.017,.098*s))
    bone('Shin'+side,'Thigh'+side,(.005,.572,.165*s))
    bone('Boot'+side,'Shin'+side,(-.042,.163,.21*s))
    bone('Upper'+side,'Chest',(-.057,1.492,.244*s))
    bone('Fore'+side,'Upper'+side,(-.034,1.272,.387*s))
    bone('Hand'+side,'Fore'+side,(.051,1.054,.534*s))
    FINGERS[side]=frame(np.array([.217,-.871,.445*s]),X)
bone('Carbine','Root',(0.,0.,0.))


def skin(v,n):
    """Blend the undersuit at each crease; boot, helmet and armour stay rigid."""
    x,y,z=v.T.copy()
    lateral=np.abs(z)
    w={name:np.zeros(len(v)) for name in S}
    shoulder=np.interp(y,[.8,1.16,1.26,1.38,1.46,1.52,1.59],
                       [.375,.285,.246,.195,.192,.19,.202])
    arms=smooth(shoulder-.031,shoulder+.031,lateral)*smooth(1.61,1.565,y)
    # The shoulder caps sit on the harness; they only follow part of the upper arm swing.
    arms*=1.-.86*smooth(1.364,1.47,y+(lateral-.283)*.65)
    skull=smooth(1.594,1.666,y)
    trunk=smooth(1.145,1.281,y)
    legs=smooth(1.105,.923,y)*(1-arms)
    w['Chest']=trunk*(1-arms)*(1-skull)
    w['Head']=skull*(1-arms)
    w['Hips']=(1-trunk)*(1-arms)-legs
    knee=smooth(.638,.511,y-.12*x)
    ankle=smooth(.236,.136,y)
    for side,s in (('L',-1),('R',1)):
        half=(s*z>0)
        w['Thigh'+side]=half*legs*(1-knee)
        w['Shin'+side]=half*legs*knee*(1-ankle)
        w['Boot'+side]=half*legs*ankle
        arm=arms*half
        crease=unit(S['Hand'+side]-S['Upper'+side])
        elbow=smooth(-.079,.073,(v-S['Fore'+side])@crease)
        basis=FINGERS[side]
        palm=(v-S['Hand'+side])@basis
        t=palm[:,0]
        wrist=smooth(-.046,.043,t)
        w['Upper'+side]=arm*(1-elbow)
        w['Fore'+side]=arm*elbow*(1-wrist)
        w['Hand'+side]=arm*elbow*wrist
        # Curl the distal phalanges around the grip. Keep the thumb opposed.
        bend=(t>.048)&(arm>.99)
        arc=np.clip((t[bend]-.055)*17.,0.,2.4)
        u=palm[bend,1].copy()
        r=.064+s*palm[bend,2]
        palm[bend,0]=.055+r*np.sin(arc)
        palm[bend,1]=u*.94
        palm[bend,2]=s*(r*np.cos(arc)-.064)
        v[bend]=palm[bend]@basis.T+S['Hand'+side]
        ns=n[bend]@basis
        ns[:,0],ns[:,2]=ns[:,0]*np.cos(arc)+s*ns[:,2]*np.sin(arc), ns[:,2]*np.cos(arc)-s*ns[:,0]*np.sin(arc)
        n[bend]=ns@basis.T
    a=np.column_stack(list(w.values()))
    assert np.min(a)>-1.e-6 and np.allclose(a.sum(1),1.)
    indices=np.argsort(-a,axis=1)[:,:4]
    weights=np.take_along_axis(a,indices,axis=1).clip(0,1)
    return indices.astype('u1'), (weights/weights.sum(1,keepdims=True)).astype('<f4')


def align(a,b):
    a,b=unit(a),unit(b)
    axis=np.cross(a,b)
    return Rotation.from_rotvec(unit(axis)*acos(float(np.clip(a@b,-1,1)))).as_matrix()


def reach(pose,names,target,pole,orient):
    """Two-link solve in world space; keep the elbow or knee on its chosen side."""
    a,b,c=names
    parent=PARENT[a]
    p,r=pose[parent]
    start=p+r@(S[a]-S[parent])
    u,v=S[b]-S[a],S[c]-S[b]
    length=np.linalg.norm(u)+np.linalg.norm(v)
    d=min(np.linalg.norm(target-start), length-.0001)
    axis=unit(target-start)
    along=(u@u-v@v+d*d)/(2*d)
    joint=axis*along+unit(pole-axis*(pole@axis))*np.sqrt(max(0,u@u-along*along))
    pose[a]=(start,align(u,joint))
    pose[b]=(start+joint,align(v,d*axis-joint))
    pose[c]=(start+d*axis,orient)


def pose(clip,t):
    """World-space joint poses, in the original weapon coordinate system."""
    if clip in ('move','limp','cabin','board','exit'):
        from assault_pace import stride
        return stride(sys.modules[__name__],clip,t)
    if clip == 'air_drop':
        from assault_drop import drop
        return drop(sys.modules[__name__],t)
    if clip in ('death','burn','corrode'):
        from assault_falls import fall
        return fall(sys.modules[__name__],clip,t)
    if clip not in ('idle','fire'):
        raise ValueError(clip)
    firing=clip=='fire'
    wave=sin(tau*t)
    sway=cos(tau*t)
    beat=(.5+.5*cos(3*tau*t))**2 if firing else 0.
    pelvis=S['Hips'].copy()
    if firing:
        pelvis+=np.array([-.007,-.060,-.014])
        hip=rot(0,-.126,0)
        chest=rot(.043,-.375,-.136+.053*beat)
        head=rot(.196,-.029,-.052+.021*beat)
        grip=np.array([.30-.055*beat,.245+.008*beat,.076])
        rifle=rot(0.,.0,.046*beat)
    else:
        pelvis[1]+=.005*wave
        hip=rot()
        chest=rot(0.,-.141+.024*wave,-.017+.012*wave)
        head=rot(.016*wave,.155*wave,.015*sway)
        grip=np.array([.243,-.007+.006*sway,.087-.008*wave])
        rifle=rot(y=1.166+.026*wave)@rot(-.053,0.,-.422+.017*sway)
    torso=pelvis+hip@(S['Chest']-S['Hips'])
    neck=torso+chest@(S['Head']-S['Chest'])
    weapon=torso+grip
    result={'Root':(np.zeros(3),I),'Hips':(pelvis,hip),'Chest':(torso,chest),'Head':(neck,head),'Carbine':(weapon,rifle)}
    for side,s in (('R',1),('L',-1)):
        leg=['Thigh'+side,'Shin'+side,'Boot'+side]
        arm=['Upper'+side,'Fore'+side,'Hand'+side]
        boot=S[leg[-1]].copy()
        if firing:
            boot[0]-=s*.238
            boot[2]=.192*s
        reach(result,leg,boot,np.array([1.,.0,.104*s]),rot(y=-.101*s if firing else 0.))
        if s>0:
            wrist,hand=np.array([-.088,.0,.04]),I
        else:
            wrist,hand=np.array([.24,-.047,-.078]),frame(Z,X)
        wanted=weapon+rifle@wrist
        reach(result,arm,wanted,np.array([-.36,-1.,s*.36]),rifle@hand@FINGERS[side].T)
    return result


def load(path):
    data=path.read_bytes()
    length=struct.unpack_from('<I',data,12)[0]
    return json.loads(data[20:20+length]),bytearray(data[28+length:])


def local_frames(absolute):
    values={}
    for name,parent in PARENT.items():
        origin,r=absolute[name]
        if parent:
            base,axes=absolute[parent]
            origin=axes.T@(origin-base)
            r=axes.T@r
        values[name]=(origin,Rotation.from_matrix(r).as_quat())
    return values


def build():
    doc,blob=load(SOURCE)
    gun,barrel=load(DIR/'carbine.glb')
    doc['asset']['generator']='FightParty / assault animation'
    nodes=doc['nodes']
    nodes[0]={'name':'Dot infantry','mesh':0,'skin':0}
    doc['scenes']=[{'nodes':[0,1]}]
    doc['meshes'][0]['name']='Armour'
    doc['materials'][0]['name']='Ivory and indigo'
    attrs=doc['meshes'][0]['primitives'][0]['attributes']

    def block(arr,kind):
        assert arr.dtype in ('<f4','u1')
        while len(blob)%4:
            blob.append(0)
        doc['bufferViews'].append({'buffer':0,'byteOffset':len(blob),'byteLength':arr.nbytes})
        blob.extend(arr.tobytes())
        acc={'bufferView':len(doc['bufferViews'])-1,'componentType':5126 if arr.dtype=='<f4' else 5121,
             'count':len(arr),'type':kind}
        if kind=='SCALAR':
            acc.update(min=[float(arr.min())],max=[float(arr.max())])
        doc['accessors'].append(acc)
        return len(doc['accessors'])-1

    def attribute(key):
        acc=doc['accessors'][attrs[key]]
        view=doc['bufferViews'][acc['bufferView']]
        return np.frombuffer(blob,'<f4',acc['count']*3,view.get('byteOffset',0)).reshape(-1,3)

    def bind():
        p=attribute('POSITION')
        n=attribute('NORMAL')
        if len(p)!=6485 or 'skins' in doc:
            raise ValueError('This weighting map is for the supplied unrigged A-pose.')
        p[:]=p@rot(y=pi/2).T
        n[:]=n@rot(y=pi/2).T
        joints,weight=skin(p,n)
        doc['accessors'][attrs['POSITION']].update(min=p.min(0).tolist(),max=p.max(0).tolist())
        return joints,weight

    joints,weights=bind()
    attrs['JOINTS_0']=block(joints,'VEC4')
    attrs['WEIGHTS_0']=block(weights,'VEC4')
    idx={name:i for i,name in enumerate(S,1)}
    rest=local_frames(pose('idle',0))
    inv=np.tile(np.eye(4,dtype='<f4'),(len(S),1,1))
    for i,(name,location) in enumerate(S.items()):
        inv[i,3,:3]=-location
        origin,quat=rest[name]
        nodes.append({'name':name,'translation':origin.tolist(),'rotation':quat.tolist()})
        if PARENT[name]:
            nodes[idx[PARENT[name]]].setdefault('children',[]).append(idx[name])
    doc['skins']=[{'name':'Field suit','skeleton':1,'joints':list(idx.values()),
                   'inverseBindMatrices':block(inv,'MAT4')}]
    # The carbine is rigid. Attach its mesh and all three sockets to a single animated joint.
    offsets={k:len(doc[k]) for k in ['bufferViews','accessors','images','textures','samplers','materials']}
    for view in gun['bufferViews']:
        view['byteOffset']=len(blob)+view.get('byteOffset',0)
    blob.extend(barrel)
    for value in gun['accessors']+gun['images']:
        value['bufferView']+=offsets['bufferViews']
    for tex in gun['textures']:
        tex['source']+=offsets['images']
        tex['sampler']+=offsets['samplers']
    for material in gun['materials']:
        for prop in [material,material['pbrMetallicRoughness']]:
            for key,value in prop.items():
                if key.endswith('Texture'):
                    value['index']+=offsets['textures']
    for key in offsets:
        doc[key].extend(gun[key])
    for prim in gun['meshes'][0]['primitives']:
        prim['material']+=offsets['materials']
        prim['indices']+=offsets['accessors']
        for key in prim['attributes']:
            prim['attributes'][key]+=offsets['accessors']
    doc['meshes'].extend(gun['meshes'])
    for node in gun['nodes'][1:]:
        if 'mesh' in node:
            node['mesh']=1
        nodes[idx['Carbine']].setdefault('children',[]).append(len(nodes))
        nodes.append(node)

    doc['animations']=[]
    spec=json.loads((PROJECT/'assets/units/expedition_assault/manifest.json').read_text())
    for state,entry in {**spec['animations'],**spec['transport']}.items():
        duration=entry['seconds']
        count=max(32,round(duration*60))

        anim={'name':state,'samplers':[],'channels':[]}
        time=block(np.linspace(0,duration,count+1,dtype='<f4'),'SCALAR')
        frames=[local_frames(pose(state,i/count)) for i in range(count+1)]
        for name,index in idx.items():
            if name=='Root':
                continue
            for k,path in enumerate(('translation','rotation')):
                values=np.array([f[name][k] for f in frames],dtype='<f4')
                if k==0 and name not in ('Hips','Carbine'):
                    continue
                if k==1:
                    for j in range(1,len(values)):
                        if values[j-1]@values[j]<0:
                            values[j]*=-1
                track=block(values,'VEC4' if k else 'VEC3')
                anim['channels'].append({'sampler':len(anim['samplers']),'target':{'node':index,'path':path}})
                anim['samplers'].append({'input':time,'output':track,'interpolation':'LINEAR'})
        doc['animations'].append(anim)

    doc['buffers'][0]['byteLength']=len(blob)
    meta=json.dumps(doc,separators=(',',':')).encode()
    meta+=b' '*(-len(meta)%4)
    output=DIR/'expedition_assault.glb'
    with output.open('wb') as f:
        f.write(struct.pack('<4sIII4s',b'glTF',2,28+len(meta)+len(blob),len(meta),b'JSON'))
        f.write(meta)
        f.write(struct.pack('<I4s',len(blob),b'BIN\x00'))
        f.write(blob)
    print(output,output.stat().st_size,'bytes')


if __name__=='__main__':
    build()
