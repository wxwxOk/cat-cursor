// Keep shader source in the Swift target for both SwiftPM and the standalone app.
enum MetalShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Hull { float4 bound; float d[24]; };
    constant float2 directions[24] = {
        float2(1,0), float2(.965925826,.258819045), float2(.866025404,.5),
        float2(.707106781,.707106781), float2(.5,.866025404), float2(.258819045,.965925826),
        float2(0,1), float2(-.258819045,.965925826), float2(-.5,.866025404),
        float2(-.707106781,.707106781), float2(-.866025404,.5), float2(-.965925826,.258819045),
        float2(-1,0), float2(-.965925826,-.258819045), float2(-.866025404,-.5),
        float2(-.707106781,-.707106781), float2(-.5,-.866025404), float2(-.258819045,-.965925826),
        float2(0,-1), float2(.258819045,-.965925826), float2(.5,-.866025404),
        float2(.707106781,-.707106781), float2(.866025404,-.5), float2(.965925826,-.258819045)
    };
    struct Frame {
        float4 grid, size, anchor, tips, mask, shadow, light, style;
    };
    struct Bone {
        float4 center, shape, inverse, slope, ground, ellipse;
    };
    float support(device const Bone &b, float2 d) {
        float2 t = float2(dot(b.shape.xy, d), dot(b.shape.yz, d));
        return dot(b.center.xy, d) + sqrt(max(1e-12f, dot(t,d)));
    }
    kernel void clearCoverage(device uint *buffer [[buffer(9)]], uint i [[thread_position_in_grid]]) {
        buffer[i] = 0;
    }
    kernel void project(device Hull *hulls [[buffer(0)]], device const Bone *bones [[buffer(4)]],
                        device const float4 *spans [[buffer(5)]], uint2 id [[thread_position_in_grid]]) {
        float4 s = spans[id.y];
        device const Bone &a = bones[uint(s.x)], &b = bones[uint(s.y)];
        if (id.x == 0) {
            float ra = max(a.shape.x,a.shape.z) + abs(a.shape.y);
            float rb = max(b.shape.x,b.shape.z) + abs(b.shape.y);
            float r = sqrt(max(ra,rb)) + 0.5f * distance(a.center.xy,b.center.xy);
            hulls[id.y].bound = float4((a.center.xy+b.center.xy)*0.5f,r,s.z);
        }
        float2 d = directions[id.x];
        hulls[id.y].d[id.x] = max(support(a,d),support(b,d)) - s.w;
    }
    kernel void contours(device const Hull *hulls [[buffer(0)]],
                         device float *out [[buffer(1)]],
                         constant Frame &f [[buffer(2)]],
                         constant uint *ends [[buffer(3)]],
                         uint3 index [[thread_position_in_grid]]) {
        uint2 size = uint2(f.size.xy);
        if (any(index.xy >= size)) return;
        float4 grid = f.grid;
        float2 p = grid.xy + float2(index.xy) * grid.z;
        float cur = 30.0f;
        for (uint i = ends[index.z]; i < ends[index.z+1]; ++i) {
            if (cur < -7) break;
            device const Hull &h = hulls[i];
            float4 b = h.bound;
            float limit = b.z + min(cur + b.w, 7.0f);
            if (limit < 0 || distance_squared(p,b.xy) > limit * limit) continue;
            float best = p.x - h.d[0];
            int k = 0;
            #pragma unroll
            for(int d = 3; d < 24; d += 3) {
                float test = dot(p,directions[d]) - h.d[d];
                if (test > best) { best = test; k = d; }
            }
            if (best > min(cur + b.w, 7.0f)) continue;
            int a = k == 0 ? 23 : k - 1;
            int c = k + 1;
            float left = dot(p,directions[a]) - h.d[a];
            float right = dot(p,directions[c]) - h.d[c];
            if (right > best) {
                do {
                    left = best;
                    best = right;
                    c = c == 23 ? 0 : c + 1;
                    right = dot(p,directions[c]) - h.d[c];
                } while (right > best);
            } else {
                while (left > best) {
                    right = best;
                    best = left;
                    a = a == 0 ? 23 : a - 1;
                    left = dot(p,directions[a]) - h.d[a];
                }
            }
            float curve = 2 * best - left - right;
            if (curve > 1e-6f) best += (right-left)*(right-left)/(8*curve);
            float blend = b.w > 0 ? max(b.w-abs(best-cur), 0.0f) / b.w : 0;
            cur = min(cur,best) - blend*blend*b.w*0.25f;
        }
        out[(index.z*size.y + index.y)*size.x + index.x] = cur;
    }

    // Planes 0...8 are body parts, 9 is the sharp silhouette. 10...13 are scratch.
    // The command buffer inherits the current frame, but each blur needs
    // distinct input and output planes. Specialize those per entry point.
    void blur(device float *g, uint2 planes, uint3 id, uint2 size) {
        if (any(id.xy >= size)) return;
        uint w = size.x, n = w*size.y, i = id.y*w + id.x;
        device float *v = g + (planes.x+id.z)*n + i;
        float value = v[0];
        if (id.y > 0 && id.y+1 < size.y) {
            int k = (id.x == 0 || id.x+1 == w) ? 0 : 1;
            int dy = int(w);
            value = (v[-dy-k]+2*v[-dy]+v[-dy+k] + 2*(v[-k]+2*v[0]+v[k])
                     + v[dy-k]+2*v[dy]+v[dy+k]) * 0.0625f;
        }
        g[(planes.y+id.z)*n+i] = value;
    }
    kernel void softenLegs(device float *g [[buffer(1)]], constant Frame &f [[buffer(2)]],
                       uint3 id [[thread_position_in_grid]]) {
        blur(g, uint2(1,10), id, uint2(f.size.xy));
    }
    kernel void finishLegs(device float *g [[buffer(1)]], constant Frame &f [[buffer(2)]],
                       uint3 id [[thread_position_in_grid]]) {
        blur(g, uint2(10,1), id, uint2(f.size.xy));
    }
    kernel void softenBody(device float *g [[buffer(1)]], constant Frame &f [[buffer(2)]],
                       uint3 id [[thread_position_in_grid]]) {
        blur(g, uint2(9,10), id, uint2(f.size.xy));
    }
    kernel void blurForward(device float *g [[buffer(1)]], constant Frame &f [[buffer(2)]],
                       uint3 id [[thread_position_in_grid]]) {
        blur(g, uint2(10,11), id, uint2(f.size.xy));
    }
    kernel void blurBackward(device float *g [[buffer(1)]], constant Frame &f [[buffer(2)]],
                       uint3 id [[thread_position_in_grid]]) {
        blur(g, uint2(11,10), id, uint2(f.size.xy));
    }
    float blendMin(float a, float b, float k) {
        float h = max(0.0f,k-abs(a-b));
        return min(a,b) - 0.25f*h*h/k;
    }
    kernel void mergeParts(device float *g [[buffer(1)]], constant Frame &f [[buffer(2)]],
                           uint i [[thread_position_in_grid]]) {
        uint n = uint(f.size.x*f.size.y);
        if (i >= n) return;
        device float *p = g+i;
        float b = p[0], h = p[6*n];
        float m = blendMin(b,h,4);
        for (uint j=1;j<=4;j++) m = min(m,blendMin(b,p[j*n],f.anchor.z));
        p[9*n] = min(m,blendMin(h,min(p[7*n],p[8*n]),f.anchor.w));
    }
    kernel void earsTail(device float *g [[buffer(1)]], constant Frame &f [[buffer(2)]],
                         uint2 id [[thread_position_in_grid]]) {
        uint2 size = uint2(f.size.xy);
        if (any(id >= size)) return;
        uint n = size.x*size.y, i = id.y*size.x + id.x;
        float2 p = f.grid.xy + float2(id)*f.grid.z;
        float d = min(distance(p,f.tips.xy),distance(p,f.tips.zw));
        float m = mix(g[i+9*n],g[i+11*n],smoothstep(4.0f,12.0f,d));
        g[i+10*n] = blendMin(m,g[i+5*n],5);
    }

    // Compact only the active crossings. Each directed edge has exactly one
    // predecessor and successor. Their table entries have independent writers.
    struct Node {
        float2 p, smoothP, normal;
        float weight, thickness;
        uint prev, next, plane;
    };
    struct Link { uint before, after; };
    void emit(uint a, uint b, uint plane, device Link *map, device Node *nodes,
              device atomic_uint *count, device const float *g, float iso, constant Frame &f) {
        uint i = atomic_fetch_add_explicit(count,1,memory_order_relaxed);
        // The next four passes run one thread per active edge, in groups of 128.
        if ((i & 127u)==0) atomic_fetch_add_explicit(count+1,1,memory_order_relaxed);
        uint w = uint(f.size.x), base = 2*plane*w*uint(f.size.y);
        uint j = a/2;
        float2 axis = (a&1) ? float2(0,1) : float2(1,0);
        float t = (iso-g[j])/(g[j+((a&1) ? w : 1)]-g[j]);
        nodes[i].p = f.grid.xy + (float2(j%w,j/w) + t*axis)*f.grid.z;
        nodes[i].plane = plane;
        nodes[i].prev = base+a;
        nodes[i].next = base+b;
        map[base+a].after = i;
        map[base+b].before = i;
    }
    kernel void trace(device const float *grid [[buffer(1)]], constant Frame &f [[buffer(2)]],
                      device Link *map [[buffer(7)]], device Node *nodes [[buffer(8)]],
                      device atomic_uint *count [[buffer(9)]], uint3 id [[thread_position_in_grid]]) {
        if (any(id.xy+1u >= uint2(f.size.xy))) return;
        if (all(id==uint3(0))) {
            atomic_store_explicit(count+2,1,memory_order_relaxed);
            atomic_store_explicit(count+3,1,memory_order_relaxed);
        }
        uint plane = id.z;
        if (plane==1 && f.style.x<=0.031f) return;
        uint w = uint(f.size.x), n = w*uint(f.size.y), j = w*id.y+id.x;
        device const float *g = grid + n*(plane<2 ? 11 : plane-1);
        float iso = plane==1 ? f.style.x : 0.0f;
        uint code = uint(g[j]<iso) + 2*uint(g[j+1]<iso) + 4*uint(g[j+w+1]<iso) + 8*uint(g[j+w]<iso);
        uint t=2*j, r=t+3, b=t+2*w, l=t+1;
        #define LINK(A,B) emit(A,B,plane,map,nodes,count,g,iso,f)
        switch (code) {
            case 1: LINK(l,t); break;
            case 2: LINK(t,r); break;
            case 3: LINK(l,r); break;
            case 4: LINK(r,b); break;
            case 5: LINK(l,t); LINK(r,b); break;
            case 6: LINK(t,b); break;
            case 7: LINK(l,b); break;
            case 8: LINK(b,l); break;
            case 9: LINK(b,t); break;
            case 10: LINK(t,r); LINK(b,l); break;
            case 11: LINK(b,r); break;
            case 12: LINK(r,l); break;
            case 13: LINK(r,t); break;
            case 14: LINK(t,l); break;
        }
        #undef LINK
    }

    // Apply the closed form of 1, 3 or 6 rounds of contour smoothing.
    constant float binomial[3][7] = {{2,1,0,0,0,0,0},{20,15,6,1,0,0,0},{924,792,495,220,66,12,1}};
    kernel void smoothNodes(device const Link *map [[buffer(7)]], device Node *v [[buffer(8)]],
                            device const uint &count [[buffer(9)]], uint i [[thread_position_in_grid]]) {
        if (i>=count) return;
        uint row = v[i].plane==0 ? 0 : (v[i].plane==1 ? 2 : 1);
        uint a=i,b=i, steps = row==2 ? 6 : (row==1 ? 3 : 1);
        float2 p = v[i].p*binomial[row][0];
        for (uint j=1;j<=steps;j++) {
            a = map[v[a].prev].before;
            b = map[v[b].next].after;
            p += (v[a].p+v[b].p)*binomial[row][j];
        }
        v[i].smoothP = p / float(1u<<(2*steps));
    }

    kernel void depths(device const float *g [[buffer(1)]], constant Frame &f [[buffer(2)]],
                       device const Bone *bones [[buffer(4)]], device const Link *map [[buffer(7)]],
                       device Node *v [[buffer(8)]], device const uint &count [[buffer(9)]],
                       uint i [[thread_position_in_grid]]) {
        if (i>=count || v[i].plane<2) return;
        uint part=v[i].plane-1, w=uint(f.size.x), h=uint(f.size.y);
        float2 p = v[i].smoothP;
        uint a=map[v[i].prev].before, b=map[v[i].next].after;
        float2 t = v[map[v[b].next].after].smoothP - v[map[v[a].prev].before].smoothP;
        float2 normal = float2(t.y,-t.x)/max(1e-6f,length(t));
        v[i].normal = normal;
        v[i].weight = 0;
        uint2 cell = uint2(clamp(round((p-f.grid.xy)/f.grid.z),float2(0),f.size.xy-1));
        float inside = -g[11*w*h+cell.y*w+cell.x];
        if (inside<=0.8f) return;
        float z=0, sum=0, bg=-1e9f;
        for (uint k=0;k<uint(f.light.w);k++) {
            device const Bone &bone=bones[k];
            uint other=uint(bone.center.w);
            float2 d=p-bone.center.xy;
            if (other==part) {
                float dist=length(d)-bone.shape.w;
                if (dist>12) continue;
                float wt=exp(-max(0.0f,dist)/1.5f);
                z+=wt*(bone.center.z+dot(d,bone.slope.xy));
                sum+=wt;
            } else if (!(part==6 && other>=7) && !(part>=7 && other==6)) {
                d+=normal*0.6f;
                if (dot(d,d)>bone.slope.z) continue;
                float hit=1-dot(float3(d.x*d.x,2*d.x*d.y,d.y*d.y),bone.inverse.xyz);
                if (hit>0) bg=max(bg,bone.center.z+dot(bone.slope.xy,d)+sqrt(hit*bone.inverse.w));
            }
        }
        if (sum<1e-9f || bg < -1e8f) return;
        float2 range=part>=7 ? float2(5,14)
                             : (part==6 ? float2(.8f,5) : float2(.6f,3.6f));
        float weight = smoothstep(range.x,range.y,z/sum-bg)*smoothstep(.8f,2.6f,inside);
        if (part>=7) {
            float d=distance(p,part==7 ? f.tips.xy : f.tips.zw);
            weight*=1-smoothstep(7.0f,15.0f,d);
        }
        v[i].weight=weight;
    }
    kernel void filterRims(device const Link *map [[buffer(7)]], device Node *v [[buffer(8)]],
                           device const uint &count [[buffer(9)]], uint i [[thread_position_in_grid]]) {
        if (i>=count || v[i].plane<2) return;
        // Close, open, and smooth with two box filters of radius two.
        float weights[25];
        uint a=i,b=i;
        weights[12]=v[i].weight;
        for (int k=1;k<=12;k++) {
            a=map[v[a].prev].before;
            b=map[v[b].next].after;
            weights[12-k]=v[a].weight;
            weights[12+k]=v[b].weight;
        }
        for (int pass=0;pass<6;pass++) {
            for (int j=0;j<21-pass*4;j++) {
                float4 r=float4(weights[j],weights[j+1],weights[j+2],weights[j+3]);
                float last=weights[j+4];
                weights[j]=pass>=4 ? (dot(r,float4(1))+last)*0.2f :
                    ((pass==0 || pass==3) ? max(max(max(r.x,r.y),max(r.z,r.w)),last)
                                          : min(min(min(r.x,r.y),min(r.z,r.w)),last));
            }
        }
        v[i].thickness=weights[0];
    }

    // Split each directed crossing between adjacent pixels. Horizontal prefix
    // sums recover non-zero winding without sending any pixels back to Swift.
    void edge(float2 a,float2 b,uint w,uint rows,device atomic_int *delta) {
        int first=clamp(int(min(a.y,b.y)+.5f),0,int(rows));
        int end=clamp(int(max(a.y,b.y)+.5f),0,int(rows));
        if (first==end) return;
        float step=(b.x-a.x)/(b.y-a.y);
        float x=a.x+(float(first)+.5f-a.y)*step;
        int sign=a.y<b.y ? 1 : -1;
        for (int row=first;row<end;row++,x+=step) {
            float px=clamp(x,0.0f,float(w-2));
            uint col=uint(px);
            int part=int(fract(px)*256)*sign;
            atomic_fetch_add_explicit(delta+row*w+col,256*sign-part,memory_order_relaxed);
            atomic_fetch_add_explicit(delta+row*w+col+1,part,memory_order_relaxed);
        }
    }
    kernel void paintNodes(constant Frame &f [[buffer(2)]], device const Link *map [[buffer(7)]],
                           device const Node *v [[buffer(8)]], device const uint &count [[buffer(9)]],
                           device atomic_int *delta [[buffer(10)]], uint i [[thread_position_in_grid]]) {
        if (i>=count) return;
        uint plane=v[i].plane, w=uint(f.mask.z), rows=uint(f.mask.w)*4;
        uint prev=map[v[i].prev].before, next=map[v[i].next].after;
        device atomic_int *out=delta+min(plane,2u)*w*rows;
        float2 scale=float2(1,4)*f.grid.w;
        float2 offset=(f.anchor.xy-f.mask.xy)*float2(1,4);
        float2 p=v[i].smoothP*scale+offset, b=v[next].smoothP*scale+offset;
        if (plane<2) {
            float2 a=v[prev].smoothP*scale+offset;
            float2 mid=(a+6*p+b)*.125f;
            edge((a+p)*.5f,mid,w,rows,out);
            edge(mid,(b+p)*.5f,w,rows,out);
            return;
        }
        if (v[i].thickness<=.04f || v[next].thickness<=.04f) return;
        float arc=0, peak=0;
        uint a=i,c=next;
        for (uint j=0;j<count;j++) {
            bool left=v[a].thickness>.04f, right=v[c].thickness>.04f;
            if (!left && !right) break;
            if (left) {
                peak=max(peak,v[a].thickness);
                arc+=distance(v[a].smoothP,v[map[v[a].next].after].smoothP);
                a=map[v[a].prev].before;
            }
            if (right) {
                peak=max(peak,v[c].thickness);
                uint k=map[v[c].next].after;
                arc+=distance(v[c].smoothP,v[k].smoothP);
                c=k;
            }
            if ((arc>9 && peak>.45f) || a==c || a==next || c==i) break;
        }
        if (arc<=9 || peak<=.45f) return;
        float2 q=p-v[i].normal*v[i].thickness*f.style.z*scale;
        float2 r=b-v[next].normal*v[next].thickness*f.style.z*scale;
        edge(p,b,w,rows,out);
        edge(b,r,w,rows,out);
        edge(r,q,w,rows,out);
        edge(q,p,w,rows,out);
    }

    float3 groundPoint(device const Bone &b,float2 d,float spread) {
        float2 t=float2(dot(b.ellipse.xy,d),dot(b.ellipse.yz,d));
        float m=sqrt(max(1e-12f,dot(t,d)));
        float offset=max(spread*b.ground.z,-.95f*m);
        return float3(b.ground.xy+t/m+d*offset,dot(b.ground.xy,d)+m+offset);
    }
    float2 shadowPoint(device const Bone &a,device const Bone &b,float2 direction,float spread,
                       constant Frame &f) {
        float3 p=groundPoint(a,direction,spread), q=groundPoint(b,direction,spread);
        return ((p.z>=q.z ? p.xy : q.xy)*f.light.xy-f.shadow.xy)*float2(1,2);
    }
    kernel void shadows(constant Frame &f [[buffer(2)]], device const Bone *bones [[buffer(4)]],
                        device atomic_int *delta [[buffer(10)]], device const uint2 *pairs [[buffer(11)]],
                        uint3 id [[thread_position_in_grid]]) {
        uint2 pair=pairs[id.y];
        device const Bone &a=bones[pair.x], &b=bones[pair.y];
        float spread=mix(-4.5f,4.5f,float(id.z)/7);
        if (spread*a.ground.z < -a.ground.w && spread*b.ground.z < -b.ground.w) return;
        float2 p=shadowPoint(a,b,directions[id.x*2],spread,f);
        float2 q=shadowPoint(a,b,directions[(id.x*2+2)%24],spread,f);
        uint w=uint(f.shadow.z), rows=uint(f.shadow.w)*2;
        edge(p,q,w,rows,delta+uint(f.mask.z*f.mask.w)*12+w*rows*id.z);
    }
    kernel void resolve(constant Frame &f [[buffer(2)]], device const int *delta [[buffer(10)]],
                        device float *coverage [[buffer(12)]], uint2 id [[thread_position_in_grid]],
                        uint lanes [[threads_per_simdgroup]]) {
        uint m=uint(f.mask.w), area=uint(f.mask.z)*m;
        bool shadow=id.y>=m*3;
        uint w=uint(shadow ? f.shadow.z : f.mask.z);
        uint index=shadow ? (id.y-m*3)*w+3*area : id.y*w;
        uint origin=shadow ? 12*area+(id.y-m*3)*2*w : id.y*4*w;
        uint count=shadow ? 16 : 4;
        int carry[16]={};
        for (uint base=0;base<w;base+=lanes) {
            uint x=base+id.x;
            float sum=0;
            for (uint j=0;j<count;j++) {
                uint row=shadow ? (j/2)*uint(f.shadow.w)*2+j%2 : j;
                int diff=x<w ? delta[origin+row*w+x] : 0;
                int total=simd_prefix_inclusive_sum(diff)+carry[j];
                carry[j]=simd_broadcast(total,lanes-1);
                sum+=float(min(256,abs(total)));
            }
            if (x<w) coverage[index+x]=shadow ? 1-pow(1-f.light.z,sum/4096) : sum/1024;
        }
    }

    struct Instance { float4 bounds, color, path; };
    struct Vertex { float4 pos [[position]]; float4 color; float4 path [[flat]]; };
    vertex Vertex vertexMain(constant Frame &f [[buffer(2)]], device const Instance *shapes [[buffer(0)]],
                             uint v [[vertex_id]], uint i [[instance_id]]) {
        Instance shape=shapes[i];
        float2 p=mix(shape.bounds.xy,shape.bounds.zw,float2(v&1,v>>1));
        float2 pixel=p*f.grid.w+f.anchor.xy;
        float2 clip=(pixel/f.size.zw*2-1)*float2(1,-1);
        return {float4(clip,0,1),shape.color,shape.path};
    }
    float pathCoverage(float2 p, float4 path, device const float4 *edges, float scale) {
        float nearest=1e10f;
        int winding=0;
        for (uint j=uint(path.y);j<uint(path.z);j++) {
            float4 line=edges[j];
            float2 a=line.xy, b=line.zw, d=b-a, q=p-a;
            float t=saturate(dot(q,d)/max(dot(d,d),1e-12f));
            nearest=min(nearest,distance_squared(q,d*t));
            float side=d.x*q.y-d.y*q.x;
            if (a.y<=p.y && b.y>p.y && side>0) winding++;
            if (b.y<=p.y && a.y>p.y && side<0) winding--;
        }
        float dist=sqrt(nearest);
        float radius=path.w;
        float inside=path.x==1 ? radius-dist : (winding==0 ? -dist : dist);
        return saturate(.5f+inside*scale);
    }
    fragment half4 fragmentMain(Vertex in [[stage_in]], constant Frame &f [[buffer(2)]],
                                device const float *mask [[buffer(12)]], device const float4 *edges [[buffer(1)]]) {
        float2 p=(in.pos.xy-f.anchor.xy)/f.grid.w;
        float2 xy=in.pos.xy-f.mask.xy;
        uint area=uint(f.mask.z*f.mask.w);
        uint index=uint(xy.y)*uint(f.mask.z)+uint(xy.x);
        uint kind=uint(in.path.x);
        bool clipped=kind>=6;
        if (clipped) kind-=6;
        float alpha=1;
        if (kind==5) {
            float2 sample=clamp(p*f.light.x-f.shadow.xy-.5f,float2(0),f.shadow.zw-1.001f);
            uint pitch=uint(f.shadow.z), j=area*3+uint(sample.y)*pitch+uint(sample.x);
            float2 t=fract(sample);
            alpha=mix(mix(mask[j],mask[j+1],t.x),mix(mask[j+pitch],mask[j+pitch+1],t.x),t.y);
        } else if (kind>=2 || clipped) {
            if (any(xy<float2(0)) || any(xy>=f.mask.zw)) return half4(0);
            alpha=mask[index+(kind>=2 ? kind-2 : 0)*area];
        }
        if (kind<=1 && alpha>0) alpha*=pathCoverage(p,float4(float(kind),in.path.yzw),edges,f.grid.w);
        return half4(half3(in.color.rgb),1)*half(alpha*in.color.a);
    }
    """
}
