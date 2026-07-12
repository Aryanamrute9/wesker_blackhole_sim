// =============================================================================
// WESKER — Sagittarius A* Simulation for Unreal Engine 5.8
// Based on ray-tracing the Kerr metric at 27,000 light-years.
// =============================================================================

struct State { float r, th, ph, pr, pth; };

struct GK {

    // -------------------------------------------------------------------------
    // PCG hashes
    float hash21(float2 p) {
        uint2 v = uint2(int2(floor(p)));
        v = v*1664525u+1013904223u;
        v.x += v.y*1140071481u; v.y += v.x*1140071481u;
        v ^= v>>16u;
        return float(v.x)/4294967296.0;
    }
    float hash31(float3 p) {
        uint3 v = uint3(int3(floor(p)));
        v = v*1664525u+1013904223u;
        v.x+=v.y*v.z; v.y+=v.z*v.x; v.z+=v.x*v.y;
        v ^= v>>16u; v.x += v.y*v.z;
        return float(v.x)/4294967296.0;
    }

    // -------------------------------------------------------------------------
    // Noise — 2D value noise (Hermite)
    float vnoise(float2 p) {
        float2 i=floor(p), f=frac(p);
        float2 u=f*f*(3.0-2.0*f);
        float a=hash21(i), b=hash21(i+float2(1,0));
        float c=hash21(i+float2(0,1)), d=hash21(i+float2(1,1));
        return lerp(lerp(a,b,u.x),lerp(c,d,u.x),u.y);
    }

    // FBM using CARTESIAN coordinates with a balanced, organic spiral domain warp
    float fbm_disk(float r, float ph, float t, float om) {
        float phi_rot = ph - om * t;
        float cx = r * cos(phi_rot);
        float cy = r * sin(phi_rot);

        float2 p = float2(cx, cy) * 0.36; // Balanced frequency scale

        // 1. Softer spiral twist
        float twist = 1.2 * log(max(r, 0.1));
        float ct = cos(twist), st = sin(twist);
        p = float2(p.x * ct - p.y * st, p.x * st + p.y * ct);

        // 2. Mild domain warp for organic flow rather than shredded lines
        float2 warp = float2(
            vnoise(p * 1.8 + float2(0.0, t * 0.04)),
            vnoise(p * 1.8 + float2(5.2, -t * 0.04))
        ) * 0.45;
        p += warp;

        float fw = length(fwidth(float2(cx, cy)));
        float atten = saturate(1.0 - fw * 0.92);

        float v=0.0, amp=0.5;
        float2 q=p;
        for(int i=0;i<5;i++){
            float a2 = (i<2) ? amp : amp*atten;
            v += a2*vnoise(q);
            q = float2(0.85*q.x-0.52*q.y, 0.52*q.x+0.85*q.y)*2.15;
            amp *= 0.5;
        }
        return v;
    }

    // -------------------------------------------------------------------------
    // Disk physics
    float disk_temperature(float r, float rin) {
        float x=max(r/rin,1.0001);
        return 8000.0*pow(x,-0.75)*pow(1.0-sqrt(1.0/x),0.25)/0.4879;
    }

    float3 blackbody_rgb(float T) {
        float t=clamp(T,1000.0,40000.0)/100.0;
        float R=1.0,G=1.0,B=1.0;
        if(t<=66.0){
            G=clamp((99.4708025861*log(t)-161.1195681661)/255.0,0.0,1.0);
            B=(t>19.0)?clamp((138.5177312231*log(t-10.0)-305.0447927307)/255.0,0.0,1.0):0.0;
        } else {
            R=clamp(329.698727446*pow(max(t-60.0,0.001),-0.1332047592)/255.0,0.0,1.0);
            G=clamp(288.1221695283*pow(max(t-60.0,0.001),-0.0755148492)/255.0,0.0,1.0);
        }
        return float3(R,G,B);
    }

    float3 shade_disk(float r, float ph, float E, float L,
                      float spin, float rin, float t, float dopp, float disk_out) {
        float om=1.0/(pow(r,1.5)+spin);
        float gtt=-(1.0-2.0/r), gtp=-2.0*spin/r;
        float gpp=r*r+spin*spin+2.0*spin*spin/r;
        float ut2=-(gtt+2.0*om*gtp+om*om*gpp);
        if(ut2<1e-6) return float3(0,0,0);
        float ut=1.0/sqrt(ut2);
        
        // Relativistic beaming (Doppler effect)
        float gfac=min(E/max(ut*(E-om*L),1e-4), 4.0);
        float gfac_s=lerp(gfac,1.0,dopp);

        float r_phys = rin + (r - rin) * (12.0 - rin) / max(disk_out - rin, 0.01);
        float T_em=disk_temperature(r_phys,rin);
        float T_obs=gfac_s*T_em;

        // Cartesian FBM with spiral domain warping — zero concentric rings
        float fv = fbm_disk(r, ph, t, om);
        
        // Balanced contrast: subtle background glow with defined highlight strands
        float tex = 0.08 + 2.1 * pow(max(fv - 0.08, 0.0), 1.6);

        float inten = pow(gfac_s,4.0) * pow(T_em/8000.0,4.0) * tex;
        float3 col = blackbody_rgb(T_obs) * inten;

        // Modulate the outer edge with noise to create jagged, wispy "loose threads" fading into space
        float thread_edge = (fv - 0.3) * 3.5; 
        float outer_fade = smoothstep(disk_out + thread_edge, (disk_out * 0.9) + thread_edge * 0.5, r);
        col *= outer_fade;

        // Cinematic color grade: push outer disk toward deep amber/orange, inner toward white
        float r_norm = saturate((r - rin) / (disk_out - rin)); // 0 at inner edge, 1 at outer
        float3 inner_tint = float3(1.00, 0.97, 0.90); // near white-hot
        float3 outer_tint = float3(1.00, 0.55, 0.18); // deep amber-orange
        float3 radial_tint = lerp(inner_tint, outer_tint, pow(r_norm, 1.4));
        float luma_pre = dot(col, float3(0.2126, 0.7152, 0.0722));
        if(luma_pre > 1e-5)
            col = lerp(col/luma_pre, radial_tint, r_norm * 0.55) * luma_pre;

        col *= 26.0; // Boost peak brightness for bloom extraction

        // Only desaturate extreme highlights (>20 nits) — keep rich warm colors on mid/outer disk
        float luma=dot(col,float3(0.2126,0.7152,0.0722));
        if(luma>1e-5) {
            float desat = smoothstep(20.0, 40.0, luma) * 0.6;
            col=lerp(col/max(luma,1e-5), float3(1.0,0.94,0.88), desat)*luma;
        }

        return col;
    }

    // -------------------------------------------------------------------------
    // Dust
    float dust_density(float r, float hgt, float ph, float t, float rin, float rout) {
        float H = 0.06 * r;
        float vert = exp(-0.5*(hgt/H)*(hgt/H));
        float radial = smoothstep(rin,rin+2.0,r)*(1.0-smoothstep(rout-4.0,rout,r));
        float phi_rot = ph - 0.08*t;
        float2 uv = float2(phi_rot*4.0, log(max(r/rin,1.001))*3.5 + hgt*0.4);
        float n = saturate(vnoise(uv)*1.8 - 0.6);
        return vert * radial * n * n * 2.5;
    }

    // -------------------------------------------------------------------------
    // Sky — more stars, slightly larger for cinematic depth
    float3 sky_color(float3 d, float rmin) {
        float3 col=float3(0.002,0.002,0.006);
        float3 p3=d*60.0; float3 cell=floor(p3);
        float rnd=hash31(cell);
        if(rnd>0.90){ // lower threshold = more stars
            float3 sp=cell+0.5+0.6*(float3(hash31(cell+1.3),hash31(cell+2.7),hash31(cell+4.1))-0.5);
            float ang=acos(clamp(dot(d,normalize(sp)),-1.0,1.0));
            // Star color variation: blue-white to warm yellow
            float3 tint=lerp(float3(0.85,0.92,1.0),float3(1.0,0.92,0.72),hash31(cell+9.9));
            float brightness = (rnd-0.90)*38.0; // slightly brighter stars
            col+=tint*brightness*exp(-(ang/0.0028)*(ang/0.0028));
        }
        return col;
    }

    // -------------------------------------------------------------------------
    // Geodesic ODE
    State add_s(State a, State b, float s) {
        State r; r.r=a.r+b.r*s; r.th=a.th+b.th*s; r.ph=a.ph+b.ph*s;
        r.pr=a.pr+b.pr*s; r.pth=a.pth+b.pth*s; return r;
    }

    State geo_rhs(State y, float E, float L, float sp) {
        float r=y.r,th=y.th,pr=y.pr,pth=y.pth;
        float s=sin(th),c=cos(th);
        float ss=max(abs(s),1e-5)*(s>=0.0?1.0:-1.0);
        float sig=r*r+sp*sp*c*c, del=r*r-2.0*r+sp*sp;
        float P=E*(r*r+sp*sp)-sp*L, W=L/ss-sp*E*ss;
        float F=del*pr*pr+pth*pth-P*P/del+W*W, Hc=F/(2.0*sig);
        State d;
        d.r=del*pr/sig; d.th=pth/sig; d.ph=(sp*P/del+W/ss)/sig;
        float dd=2.0*r-2.0;
        float Fr=dd*pr*pr-(2.0*P*(2.0*E*r)*del-P*P*dd)/(del*del);
        float Ft=2.0*W*(-L*c/(ss*ss)-sp*E*c);
        d.pr=-(Fr-2.0*Hc*2.0*r)/(2.0*sig);
        d.pth=-(Ft-2.0*Hc*(-2.0*sp*sp*s*c))/(2.0*sig);
        return d;
    }

    State rk4(State y, float h, float E, float L, float sp) {
        State k1=geo_rhs(y,E,L,sp);
        State k2=geo_rhs(add_s(y,k1,0.5*h),E,L,sp);
        State k3=geo_rhs(add_s(y,k2,0.5*h),E,L,sp);
        State k4=geo_rhs(add_s(y,k3,h),E,L,sp);
        State res;
        res.r  =y.r  +(h/6.0)*(k1.r+2.0*k2.r+2.0*k3.r+k4.r);
        res.th =y.th +(h/6.0)*(k1.th+2.0*k2.th+2.0*k3.th+k4.th);
        res.ph =y.ph +(h/6.0)*(k1.ph+2.0*k2.ph+2.0*k3.ph+k4.ph);
        res.pr =y.pr +(h/6.0)*(k1.pr+2.0*k2.pr+2.0*k3.pr+k4.pr);
        res.pth=y.pth+(h/6.0)*(k1.pth+2.0*k2.pth+2.0*k3.pth+k4.pth);
        return res;
    }

    float3 escape_dir(State y, float E, float L, float sp) {
        float sth=sin(y.th),cth=cos(y.th),sph=sin(y.ph),cph=cos(y.ph),r=y.r;
        float sig=r*r+sp*sp*cth*cth, del=r*r-2.0*r+sp*sp;
        float dr=del*y.pr/sig, dth=y.pth/sig;
        float ss=max(abs(sth),0.008)*(sth>=0.0?1.0:-1.0);
        float Pv=E*(r*r+sp*sp)-sp*L;
        float sth_dph=(sp*Pv*sth/del+L/ss-sp*E*sth)/sig;
        return normalize(float3(
            dr*sth*cph+r*cth*cph*dth-r*sph*sth_dph,
            dr*sth*sph+r*cth*sph*dth+r*cph*sth_dph,
            dr*cth-r*sth*dth));
    }

    float dst_seg(float2 p, float2 a, float2 b) {
        float2 pa = p - a, ba = b - a;
        float h = clamp(dot(pa, ba)/dot(ba, ba), 0.0, 1.0);
        return length(pa - ba*h);
    }

    float draw_vector_char(int code, float2 uv)
    {
        // Subtle serif-slanted skew
        uv.x = uv.x - 0.04 * (0.5 - uv.y);
        
        float d = 999.0;
        
        if (code == 'M') {
            d = min(d, dst_seg(uv, float2(0.2, 0.1), float2(0.2, 0.9)));
            d = min(d, dst_seg(uv, float2(0.8, 0.1), float2(0.8, 0.9)));
            d = min(d, dst_seg(uv, float2(0.2, 0.1), float2(0.5, 0.75)));
            d = min(d, dst_seg(uv, float2(0.8, 0.1), float2(0.5, 0.75)));
            d = min(d, dst_seg(uv, float2(0.12, 0.1), float2(0.28, 0.1)));
            d = min(d, dst_seg(uv, float2(0.72, 0.1), float2(0.88, 0.1)));
            d = min(d, dst_seg(uv, float2(0.12, 0.9), float2(0.28, 0.9)));
            d = min(d, dst_seg(uv, float2(0.72, 0.9), float2(0.88, 0.9)));
        }
        else if (code == 'A') {
            d = min(d, dst_seg(uv, float2(0.5, 0.1), float2(0.2, 0.9)));
            d = min(d, dst_seg(uv, float2(0.5, 0.1), float2(0.8, 0.9)));
            d = min(d, dst_seg(uv, float2(0.3, 0.65), float2(0.7, 0.65)));
            d = min(d, dst_seg(uv, float2(0.12, 0.9), float2(0.28, 0.9)));
            d = min(d, dst_seg(uv, float2(0.72, 0.9), float2(0.88, 0.9)));
        }
        else if (code == 'S') {
            d = min(d, dst_seg(uv, float2(0.35, 0.1), float2(0.65, 0.1)));
            d = min(d, dst_seg(uv, float2(0.3, 0.15), float2(0.3, 0.4)));
            d = min(d, dst_seg(uv, float2(0.3, 0.5), float2(0.7, 0.5)));
            d = min(d, dst_seg(uv, float2(0.7, 0.6), float2(0.7, 0.85)));
            d = min(d, dst_seg(uv, float2(0.35, 0.9), float2(0.65, 0.9)));
            d = min(d, dst_seg(uv, float2(0.65, 0.1), float2(0.65, 0.2)));
            d = min(d, dst_seg(uv, float2(0.35, 0.8), float2(0.35, 0.9)));
        }
        else if (code == 'P') {
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.25, 0.9)));
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.65, 0.1)));
            d = min(d, dst_seg(uv, float2(0.65, 0.1), float2(0.65, 0.5)));
            d = min(d, dst_seg(uv, float2(0.25, 0.5), float2(0.65, 0.5)));
            d = min(d, dst_seg(uv, float2(0.15, 0.1), float2(0.35, 0.1)));
            d = min(d, dst_seg(uv, float2(0.15, 0.9), float2(0.35, 0.9)));
        }
        else if (code == 'I') {
            d = min(d, dst_seg(uv, float2(0.5, 0.1), float2(0.5, 0.9)));
            d = min(d, dst_seg(uv, float2(0.35, 0.1), float2(0.65, 0.1)));
            d = min(d, dst_seg(uv, float2(0.35, 0.9), float2(0.65, 0.9)));
        }
        else if (code == 'N') {
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.25, 0.9)));
            d = min(d, dst_seg(uv, float2(0.75, 0.1), float2(0.75, 0.9)));
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.75, 0.9)));
            d = min(d, dst_seg(uv, float2(0.15, 0.1), float2(0.35, 0.1)));
            d = min(d, dst_seg(uv, float2(0.15, 0.9), float2(0.35, 0.9)));
            d = min(d, dst_seg(uv, float2(0.65, 0.1), float2(0.85, 0.1)));
            d = min(d, dst_seg(uv, float2(0.65, 0.9), float2(0.85, 0.9)));
        }
        else if (code == 'D') {
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.25, 0.9)));
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.6, 0.1)));
            d = min(d, dst_seg(uv, float2(0.7, 0.2), float2(0.7, 0.8)));
            d = min(d, dst_seg(uv, float2(0.25, 0.9), float2(0.6, 0.9)));
            d = min(d, dst_seg(uv, float2(0.6, 0.1), float2(0.7, 0.2)));
            d = min(d, dst_seg(uv, float2(0.6, 0.9), float2(0.7, 0.8)));
            d = min(d, dst_seg(uv, float2(0.15, 0.1), float2(0.35, 0.1)));
            d = min(d, dst_seg(uv, float2(0.15, 0.9), float2(0.35, 0.9)));
        }
        else if (code == 'T') {
            d = min(d, dst_seg(uv, float2(0.5, 0.1), float2(0.5, 0.9)));
            d = min(d, dst_seg(uv, float2(0.2, 0.1), float2(0.8, 0.1)));
            d = min(d, dst_seg(uv, float2(0.2, 0.1), float2(0.2, 0.22)));
            d = min(d, dst_seg(uv, float2(0.8, 0.1), float2(0.8, 0.22)));
            d = min(d, dst_seg(uv, float2(0.35, 0.9), float2(0.65, 0.9)));
        }
        else if (code == 'C') {
            d = min(d, dst_seg(uv, float2(0.35, 0.1), float2(0.75, 0.1)));
            d = min(d, dst_seg(uv, float2(0.25, 0.2), float2(0.25, 0.8)));
            d = min(d, dst_seg(uv, float2(0.25, 0.2), float2(0.35, 0.1)));
            d = min(d, dst_seg(uv, float2(0.25, 0.8), float2(0.35, 0.9)));
            d = min(d, dst_seg(uv, float2(0.35, 0.9), float2(0.75, 0.9)));
            d = min(d, dst_seg(uv, float2(0.75, 0.1), float2(0.75, 0.22)));
            d = min(d, dst_seg(uv, float2(0.75, 0.78), float2(0.75, 0.9)));
        }
        else if (code == 'E') {
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.25, 0.9)));
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.75, 0.1)));
            d = min(d, dst_seg(uv, float2(0.25, 0.5), float2(0.65, 0.5)));
            d = min(d, dst_seg(uv, float2(0.25, 0.9), float2(0.75, 0.9)));
            d = min(d, dst_seg(uv, float2(0.15, 0.1), float2(0.35, 0.1)));
            d = min(d, dst_seg(uv, float2(0.15, 0.9), float2(0.35, 0.9)));
            d = min(d, dst_seg(uv, float2(0.75, 0.1), float2(0.75, 0.22)));
            d = min(d, dst_seg(uv, float2(0.75, 0.78), float2(0.75, 0.9)));
        }
        else if (code == 'R') {
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.25, 0.9)));
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.65, 0.1)));
            d = min(d, dst_seg(uv, float2(0.65, 0.1), float2(0.65, 0.5)));
            d = min(d, dst_seg(uv, float2(0.25, 0.5), float2(0.65, 0.5)));
            d = min(d, dst_seg(uv, float2(0.5, 0.5), float2(0.75, 0.9)));
            d = min(d, dst_seg(uv, float2(0.15, 0.1), float2(0.35, 0.1)));
            d = min(d, dst_seg(uv, float2(0.15, 0.9), float2(0.35, 0.9)));
            d = min(d, dst_seg(uv, float2(0.65, 0.9), float2(0.85, 0.9)));
        }
        else if (code == 'H') {
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.25, 0.9)));
            d = min(d, dst_seg(uv, float2(0.75, 0.1), float2(0.75, 0.9)));
            d = min(d, dst_seg(uv, float2(0.25, 0.5), float2(0.75, 0.5)));
            d = min(d, dst_seg(uv, float2(0.15, 0.1), float2(0.35, 0.1)));
            d = min(d, dst_seg(uv, float2(0.15, 0.9), float2(0.35, 0.9)));
            d = min(d, dst_seg(uv, float2(0.65, 0.1), float2(0.85, 0.1)));
            d = min(d, dst_seg(uv, float2(0.65, 0.9), float2(0.85, 0.9)));
        }
        else if (code == 'F') {
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.25, 0.9)));
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.75, 0.1)));
            d = min(d, dst_seg(uv, float2(0.25, 0.5), float2(0.65, 0.5)));
            d = min(d, dst_seg(uv, float2(0.15, 0.1), float2(0.35, 0.1)));
            d = min(d, dst_seg(uv, float2(0.15, 0.9), float2(0.35, 0.9)));
            d = min(d, dst_seg(uv, float2(0.75, 0.1), float2(0.75, 0.22)));
        }
        else if (code == 'O') {
            d = min(d, dst_seg(uv, float2(0.35, 0.1), float2(0.65, 0.1)));
            d = min(d, dst_seg(uv, float2(0.35, 0.9), float2(0.65, 0.9)));
            d = min(d, dst_seg(uv, float2(0.25, 0.2), float2(0.25, 0.8)));
            d = min(d, dst_seg(uv, float2(0.75, 0.2), float2(0.75, 0.8)));
            d = min(d, dst_seg(uv, float2(0.25, 0.2), float2(0.35, 0.1)));
            d = min(d, dst_seg(uv, float2(0.65, 0.1), float2(0.75, 0.2)));
            d = min(d, dst_seg(uv, float2(0.25, 0.8), float2(0.35, 0.9)));
            d = min(d, dst_seg(uv, float2(0.65, 0.9), float2(0.75, 0.8)));
        }
        else if (code == 'L') {
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.25, 0.9)));
            d = min(d, dst_seg(uv, float2(0.25, 0.9), float2(0.75, 0.9)));
            d = min(d, dst_seg(uv, float2(0.15, 0.1), float2(0.35, 0.1)));
            d = min(d, dst_seg(uv, float2(0.75, 0.78), float2(0.75, 0.9)));
        }
        else if (code == '.') {
            d = min(d, dst_seg(uv, float2(0.5, 0.82), float2(0.5, 0.88)));
        }
        else if (code == '-') {
            d = min(d, dst_seg(uv, float2(0.35, 0.5), float2(0.65, 0.5)));
        }
        else if (code == '0') {
            d = min(d, dst_seg(uv, float2(0.35, 0.1), float2(0.65, 0.1)));
            d = min(d, dst_seg(uv, float2(0.35, 0.9), float2(0.65, 0.9)));
            d = min(d, dst_seg(uv, float2(0.25, 0.2), float2(0.25, 0.8)));
            d = min(d, dst_seg(uv, float2(0.75, 0.2), float2(0.75, 0.8)));
            d = min(d, dst_seg(uv, float2(0.25, 0.2), float2(0.35, 0.1)));
            d = min(d, dst_seg(uv, float2(0.65, 0.1), float2(0.75, 0.2)));
            d = min(d, dst_seg(uv, float2(0.25, 0.8), float2(0.35, 0.9)));
            d = min(d, dst_seg(uv, float2(0.65, 0.9), float2(0.75, 0.8)));
        }
        else if (code == '1') {
            d = min(d, dst_seg(uv, float2(0.5, 0.1), float2(0.5, 0.9)));
            d = min(d, dst_seg(uv, float2(0.5, 0.1), float2(0.35, 0.25)));
            d = min(d, dst_seg(uv, float2(0.3, 0.9), float2(0.7, 0.9)));
        }
        else if (code == '2') {
            d = min(d, dst_seg(uv, float2(0.3, 0.1), float2(0.7, 0.1)));
            d = min(d, dst_seg(uv, float2(0.7, 0.1), float2(0.7, 0.4)));
            d = min(d, dst_seg(uv, float2(0.7, 0.4), float2(0.3, 0.9)));
            d = min(d, dst_seg(uv, float2(0.3, 0.9), float2(0.75, 0.9)));
            d = min(d, dst_seg(uv, float2(0.75, 0.78), float2(0.75, 0.9)));
        }
        else if (code == '3') {
            d = min(d, dst_seg(uv, float2(0.3, 0.1), float2(0.7, 0.1)));
            d = min(d, dst_seg(uv, float2(0.7, 0.1), float2(0.7, 0.9)));
            d = min(d, dst_seg(uv, float2(0.3, 0.9), float2(0.7, 0.9)));
            d = min(d, dst_seg(uv, float2(0.4, 0.5), float2(0.7, 0.5)));
        }
        else if (code == '4') {
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.25, 0.55)));
            d = min(d, dst_seg(uv, float2(0.2, 0.55), float2(0.75, 0.55)));
            d = min(d, dst_seg(uv, float2(0.6, 0.1), float2(0.6, 0.9)));
            d = min(d, dst_seg(uv, float2(0.45, 0.9), float2(0.75, 0.9)));
        }
        else if (code == '5') {
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.7, 0.1)));
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.25, 0.45)));
            d = min(d, dst_seg(uv, float2(0.25, 0.45), float2(0.65, 0.45)));
            d = min(d, dst_seg(uv, float2(0.65, 0.45), float2(0.65, 0.8)));
            d = min(d, dst_seg(uv, float2(0.3, 0.9), float2(0.6, 0.9)));
            d = min(d, dst_seg(uv, float2(0.25, 0.8), float2(0.25, 0.9)));
        }
        else if (code == '6') {
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.25, 0.9)));
            d = min(d, dst_seg(uv, float2(0.25, 0.9), float2(0.65, 0.9)));
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.65, 0.1)));
            d = min(d, dst_seg(uv, float2(0.25, 0.5), float2(0.65, 0.5)));
            d = min(d, dst_seg(uv, float2(0.65, 0.5), float2(0.65, 0.9)));
        }
        else if (code == '7') {
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.75, 0.1)));
            d = min(d, dst_seg(uv, float2(0.75, 0.1), float2(0.4, 0.9)));
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.25, 0.22)));
            d = min(d, dst_seg(uv, float2(0.3, 0.9), float2(0.5, 0.9)));
        }
        else if (code == '8') {
            d = min(d, dst_seg(uv, float2(0.35, 0.1), float2(0.65, 0.1)));
            d = min(d, dst_seg(uv, float2(0.35, 0.9), float2(0.65, 0.9)));
            d = min(d, dst_seg(uv, float2(0.25, 0.2), float2(0.25, 0.8)));
            d = min(d, dst_seg(uv, float2(0.75, 0.2), float2(0.75, 0.8)));
            d = min(d, dst_seg(uv, float2(0.25, 0.2), float2(0.35, 0.1)));
            d = min(d, dst_seg(uv, float2(0.65, 0.1), float2(0.75, 0.2)));
            d = min(d, dst_seg(uv, float2(0.25, 0.8), float2(0.35, 0.9)));
            d = min(d, dst_seg(uv, float2(0.65, 0.9), float2(0.75, 0.8)));
            d = min(d, dst_seg(uv, float2(0.25, 0.5), float2(0.75, 0.5)));
        }
        else if (code == '9') {
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.75, 0.1)));
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.25, 0.5)));
            d = min(d, dst_seg(uv, float2(0.25, 0.5), float2(0.75, 0.5)));
            d = min(d, dst_seg(uv, float2(0.75, 0.1), float2(0.75, 0.9)));
            d = min(d, dst_seg(uv, float2(0.25, 0.9), float2(0.75, 0.9)));
        }
        else if (code == '=') {
            d = min(d, dst_seg(uv, float2(0.3, 0.4), float2(0.7, 0.4)));
            d = min(d, dst_seg(uv, float2(0.3, 0.6), float2(0.7, 0.6)));
        }
        else if (code == 'Y') {
            d = min(d, dst_seg(uv, float2(0.25, 0.1), float2(0.5, 0.5)));
            d = min(d, dst_seg(uv, float2(0.75, 0.1), float2(0.5, 0.5)));
            d = min(d, dst_seg(uv, float2(0.5, 0.5), float2(0.5, 0.9)));
            d = min(d, dst_seg(uv, float2(0.15, 0.1), float2(0.35, 0.1)));
            d = min(d, dst_seg(uv, float2(0.65, 0.1), float2(0.85, 0.1)));
            d = min(d, dst_seg(uv, float2(0.35, 0.9), float2(0.65, 0.9)));
        }
        else if (code == '%') {
            // Diagonal slash line
            d = min(d, dst_seg(uv, float2(0.7, 0.15), float2(0.3, 0.85)));
            // Top-left circle/box (0.35, 0.3)
            d = min(d, dst_seg(uv, float2(0.35, 0.25), float2(0.45, 0.25)));
            d = min(d, dst_seg(uv, float2(0.35, 0.35), float2(0.45, 0.35)));
            d = min(d, dst_seg(uv, float2(0.35, 0.25), float2(0.35, 0.35)));
            d = min(d, dst_seg(uv, float2(0.45, 0.25), float2(0.45, 0.35)));
            // Bottom-right circle/box (0.65, 0.7)
            d = min(d, dst_seg(uv, float2(0.55, 0.65), float2(0.65, 0.65)));
            d = min(d, dst_seg(uv, float2(0.55, 0.75), float2(0.65, 0.75)));
            d = min(d, dst_seg(uv, float2(0.55, 0.65), float2(0.55, 0.75)));
            d = min(d, dst_seg(uv, float2(0.65, 0.65), float2(0.65, 0.75)));
        }
        return d;
    }
};

// =============================================================================
// MAIN
// =============================================================================
GK G;
float spin=max(abs(Spin),0.0001);
float BHMass=max(BlackHoleMass,0.05);
float k_scale=0.00075/max(SizeScale,0.01);

float r_isco;
{
    float av=abs(spin);
    float z1=1.0+pow(1.0-av*av,1.0/3.0)*(pow(1.0+av,1.0/3.0)+pow(1.0-av,1.0/3.0));
    float z2=sqrt(3.0*av*av+z1*z1);
    r_isco=3.0+z2+((spin>=0.0)?-1.0:1.0)*sqrt((3.0-z1)*(3.0+z1+2.0*z2));
}
// DO NOT scale the internal radii by BHMass because the integration is done in normalized units (M = 1)
// The camera position coordinates are divided by BHMass below.

float DISK_OUT=32.0*max(SizeScale,0.1);
float R_ESCAPE=120.0*max(SizeScale,0.1);
float H0_val=0.16;
float r_h=1.0+sqrt(1.0-spin*spin);
float rstop=r_h+0.02;
float PI_VAL=3.14159265;

float3 final_color=float3(0,0,0);
float total_steps=0.0;

float2 off0=float2(-0.25,-0.25), off1=float2(0.25,-0.25);
float2 off2=float2(-0.25,0.25),  off3=float2(0.25,0.25);

float3 view_dir = -CamVec;
float3 fwd = ResolvedView.ViewForward;
float dist_fwd = dot(view_dir, fwd);
float3 transverse = view_dir - fwd * dist_fwd;
float3 cam_fwd = normalize(fwd * dist_fwd + transverse / max(SizeScale, 0.01));
float3 cam_right=normalize(cross(cam_fwd,float3(0,0,1)));
float3 cam_up=cross(cam_right,cam_fwd);

// ---- Automatic Camera Position Correction ----
float3 true_relative_cam_pos = CamPos;
if (length(ddx(CamPos)) + length(ddy(CamPos)) > 1e-3)
{
    float3 pixel_pos = DFDemote(Parameters.AbsoluteWorldPosition);
    float3 bh_pos = pixel_pos - CamPos;
    true_relative_cam_pos = DFDemote(ResolvedView.WorldCameraOrigin) - bh_pos;
}

// ---- Camera distance telemetry (computed once, outside the AA loop) ----
float3 pc_tel = (true_relative_cam_pos * k_scale) / BHMass;
float w2_tel = dot(pc_tel, pc_tel) - spin * spin;
float rr_cam = sqrt(max(0.5 * (w2_tel + sqrt(w2_tel * w2_tel + 4.0 * spin * spin * pc_tel.z * pc_tel.z)), 1e-5));
float dist_from_horizon_rs = (rr_cam - r_h) / 2.0;  // in Schwarzschild radii
float dist_normalized = saturate(dist_from_horizon_rs / 50.0);   // 0..1 over 50 RS range

// Screen-space UV for HUD (ViewportUV is a standard UE built-in, we use ScreenPosition)
// We'll use the top-left corner: UV.x in [0, 0.25], UV.y in [0, 0.03]
// The HUD bar is drawn after final compositing, below.
// ---- End telemetry setup ----

for(int si=0;si<4;si++)
{
    float2 jit=(si==0)?off0:(si==1)?off1:(si==2)?off2:off3;
    float3 dc=normalize(cam_fwd+jit.x*0.00065*cam_right+jit.y*0.00065*cam_up);
    float3 pc=(true_relative_cam_pos*k_scale)/BHMass;

    float w2=dot(pc,pc)-spin*spin;
    float rr=sqrt(max(0.5*(w2+sqrt(w2*w2+4.0*spin*spin*pc.z*pc.z)),1e-5));
    float thc=acos(clamp(pc.z/max(rr,1e-5),-1.0,1.0));
    float phc=atan2(pc.y,pc.x);
    float max_hs=max(rr*0.05,2.2);

    float sth0=sin(thc),cth0=cos(thc),sph0=sin(phc),cph0=cos(phc);
    float ra2=rr*rr+spin*spin;
    float3 ur=normalize(float3(rr/sqrt(ra2)*sth0*cph0,rr/sqrt(ra2)*sth0*sph0,cth0));
    float3 uth=normalize(float3(sqrt(ra2)*cth0*cph0,sqrt(ra2)*cth0*sph0,-rr*sth0));
    float3 dphv=float3(-sqrt(ra2)*sth0*sph0,sqrt(ra2)*sth0*cph0,0.0);
    float3 uph=(length(dphv)>1e-4)?normalize(dphv):float3(0,0,1);

    float nr=dot(dc,ur),nth=dot(dc,uth),nph=dot(dc,uph);
    float sv=max(abs(sin(thc)),1e-5)*(sin(thc)>=0.0?1.0:-1.0);
    float cv=cos(thc);
    float sig0=rr*rr+spin*spin*cv*cv, del0=rr*rr-2.0*rr+spin*spin;
    float A2=ra2*ra2-spin*spin*del0*sv*sv;
    float gtt0=-(1.0-2.0*rr/sig0),gtp0=-2.0*spin*rr*sv*sv/sig0,gpp0=A2*sv*sv/sig0;
    float omz=2.0*spin*rr/A2, al=sqrt(del0*sig0/A2);
    float pt=1.0/al, ppv=omz/al+nph/sqrt(gpp0);
    float E=-(gtt0*pt+gtp0*ppv), L=gtp0*pt+gpp0*ppv;
    float pr0=nr*sqrt(sig0/del0), pth0=nth*sqrt(sig0);

    float3 out_col=float3(0,0,0);
    float3 dust_accum=float3(0,0,0);
    float3 glow_accum=float3(0,0,0); // Accumulates independent in-shader volumetric glow
    float dust_trans=1.0;
    float min_sin_th=1.0;

    State y; y.r=rr;y.th=thc;y.ph=phc;y.pr=pr0;y.pth=pth0;
    int done=0, step=0;
    float rmin=rr;
    float prev_cos=cos(thc);

    while(done==0&&step<300)
    {
        float hs=H0_val*clamp(y.r*0.25,0.04,max_hs);
        hs*=clamp((y.r-rstop)*2.0,0.05,1.0);
        hs*=clamp(abs(cos(y.th))*10.0,0.35,1.0);

        State yn=G.rk4(y,hs,E,L,spin);
        if (abs(sin(yn.th)) < 0.008) { done = 2; break; }

        // Volumetric dust
        if(DustIntensity>0.001)
        {
            float hgt=yn.r*cos(yn.th);
            float rad=yn.r*sin(yn.th);
            float density=G.dust_density(rad,hgt,yn.ph,Time,r_isco,DISK_OUT);
            float3 d_color=DustColor.rgb*DustIntensity;
            dust_accum+=dust_trans*density*d_color*hs;
            dust_trans*=exp(-density*hs*0.8);
        }

        // Analytic Volumetric Glow: independent in-shader bloom, Doppler-asymmetric
        if (yn.r >= r_isco && yn.r <= DISK_OUT)
        {
            float hgt = yn.r * cos(yn.th);
            float scale_h = 0.085 * yn.r; // thicker glow band = larger hemispheres
            float vert_falloff = exp(-abs(hgt) / scale_h);
            if (vert_falloff > 0.005)
            {
                float r_phys = r_isco + (yn.r - r_isco) * (12.0 - r_isco) / max(DISK_OUT - r_isco, 0.01);
                float T_em = G.disk_temperature(r_phys, r_isco);
                float om = 1.0 / (pow(yn.r, 1.5) + spin);
                float gtt = -(1.0 - 2.0 / yn.r), gtp = -2.0 * spin / yn.r;
                float gpp = yn.r * yn.r + spin * spin + 2.0 * spin * spin / yn.r;
                float ut2 = max(-(gtt + 2.0 * om * gtp + om * om * gpp), 1e-6);
                float ut = 1.0 / sqrt(ut2);
                float gfac = min(E / max(ut * (E - om * L), 1e-4), 4.0);
                float gfac_s = lerp(gfac, 1.0, DopplerSuppression);

                // Radial color tinting for the glow — orange at outer, warm white at inner
                float r_norm_g = saturate((yn.r - r_isco) / (DISK_OUT - r_isco));
                float3 glow_tint = lerp(float3(1.0,0.96,0.90), float3(1.0,0.60,0.20), pow(r_norm_g,1.2));

                float3 glow_color = G.blackbody_rgb(gfac_s * T_em) * glow_tint;
                float glow_intensity = pow(gfac_s, 4.0) * pow(T_em / 8000.0, 4.0);

                // Outer edge fade matches the surface disk threads to keep wisps consistent
                float glow_fv = G.fbm_disk(yn.r, yn.ph, Time, om);
                float glow_thread = (glow_fv - 0.3) * 2.5;
                float glow_outer_fade = smoothstep(DISK_OUT + glow_thread, (DISK_OUT * 0.9) + glow_thread * 0.5, yn.r);

                glow_accum += glow_color * glow_intensity * vert_falloff * 0.6 * hs * glow_outer_fade;
            }
        }

        // Polar folding
        if(yn.th<0.0){yn.th=-yn.th;yn.ph+=PI_VAL;yn.pth=-yn.pth;}
        else if(yn.th>PI_VAL){yn.th=2.0*PI_VAL-yn.th;yn.ph+=PI_VAL;yn.pth=-yn.pth;}
        yn.ph=fmod(yn.ph,2.0*PI_VAL);
        if(yn.ph<0.0)yn.ph+=2.0*PI_VAL;
        if (yn.r >= r_h) rmin = min(rmin, yn.r);
        if (abs(sin(yn.th)) < 0.01)
{
    float3 edir = G.escape_dir(yn, E, L, spin);
    float3 sk = G.sky_color(edir, rmin);
    float gf = sqrt(max(0.02, 1.0 - r_h / max(rmin, r_h + 0.01)));
    sk *= float3(gf, gf*sqrt(gf), gf*gf);
    float fade = smoothstep(0.0, 0.01, abs(sin(yn.th)));
    out_col = sk * fade;
    done = 3;
    break;
}

        // Polar singularity check removed to prevent circular blackouts

        // Disk crossing
        float new_cos=cos(yn.th);
        if(prev_cos*new_cos<0.0)
        {
            float fc=prev_cos/(prev_cos-new_cos);
            float rx=lerp(y.r,yn.r,fc);
            float phx=lerp(y.ph,yn.ph,fc);
            if(rx>=r_isco&&rx<=DISK_OUT)
            {
                out_col=G.shade_disk(rx,phx,E,L,spin,r_isco,Time,DopplerSuppression,DISK_OUT);
                done=1;
            }
        }

        if(done==0)
        {
            if(yn.r<rstop){done=2;}
            else if(yn.r>R_ESCAPE&&yn.r>y.r)
            {
                float3 edir=G.escape_dir(yn,E,L,spin);
                float3 sk=G.sky_color(edir,rmin);
                float gf=sqrt(max(0.02,1.0-r_h/max(rmin, r_h + 0.01)));
                sk*=float3(gf,gf*sqrt(gf),gf*gf);
                out_col=sk;
                done=3;
            }
        }
        prev_cos=new_cos;
        y=yn; step++;
    }

    if(done==0&&y.r>rstop)
    {
        float3 edir=G.escape_dir(y,E,L,spin);
        float3 sk=G.sky_color(edir,rmin);
        float gf=sqrt(max(0.02,1.0-r_h/max(rmin, r_h + 0.01)));
        sk*=float3(gf,gf*sqrt(gf),gf*gf);
        out_col=sk;
    }

    if(done==2)
    {
        out_col = float3(0.0, 0.0, 0.0);
    }

    float polar_fade=1.0;
    out_col*=polar_fade;
    dust_accum*=polar_fade;
    glow_accum*=polar_fade;
    
    // Composite dust and analytic volumetric glow in front of the final background structure/sky
    out_col = out_col * dust_trans + dust_accum + glow_accum;

    // Hawking Radiation: quantum boundary glow at the event horizon boundary (rmin near r_h)
    // Exaggerated and widened for clear visualization in the Unreal viewport.
    // Placed after dust compositing so it is not absorbed by the dense accretion dust.
    float hawking_dist = abs(rmin - r_h);
    float hawking_glow = exp(-hawking_dist * 2.5); // wider profile
    float edge_factor = (done == 2) ? smoothstep(12.0, 50.0, float(step)) : 1.0;
    out_col += float3(0.15, 0.45, 1.0) * hawking_glow * 22.0 * edge_factor; // intense HDR scale glow

    final_color+=out_col;
    total_steps+=float(step);
}

// Debug step count heatmap
if(DebugStepCount>0.5){
    float avg=total_steps*0.25/300.0;
    return float3(avg,avg,avg);
}

// 4-sample average
float3 c=final_color*0.25;
c*=Exposure;

// Saturation
float lm=dot(c,float3(0.2126,0.7152,0.0722));
c=lerp(float3(lm,lm,lm),c,Saturation);

// Contrast pivot 0.18
c=max(float3(0,0,0),(c-0.18)*Contrast+0.18);

// Tint — only on bright near-white highlights, preserves orange disk color
float lm2=dot(c,float3(0.2126,0.7152,0.0722));
float3 tc=TintColor.rgb*(lm2/max(dot(TintColor.rgb,float3(0.2126,0.7152,0.0722)),1e-4));
c=lerp(c,tc,TintAmount*saturate(lm2-0.7));

// ---- HUD: Telemetry Container Box ----
float2 uv = GetViewportUV(Parameters);
float2 pixel_coord = uv * View.ViewSizeAndInvSize.xy;
float container_x0 = 0.018 * View.ViewSizeAndInvSize.x;
float container_x1 = container_x0 + 215.0;
float container_y0 = 0.02 * View.ViewSizeAndInvSize.y;
float container_y1 = container_y0 + 74.0;

// Dynamic outline color based on proximity
float dist_val_container = dist_from_horizon_rs;
float3 border_col = float3(0.15, 0.15, 0.15); // Dark outline by default
if (dist_val_container < 10.0) border_col = float3(0.9, 0.5, 0.0); // Orange
if (dist_val_container < 3.0)  border_col = float3(0.9, 0.0, 0.0); // Red

if (pixel_coord.x >= container_x0 && pixel_coord.x <= container_x1 && pixel_coord.y >= container_y0 && pixel_coord.y <= container_y1)
{
    float3 container_bg = float3(0.96, 0.96, 0.96); // Clean off-white background
    c = container_bg;

    float px_dist_x = min(pixel_coord.x - container_x0, container_x1 - pixel_coord.x);
    float px_dist_y = min(pixel_coord.y - container_y0, container_y1 - pixel_coord.y);
    if (px_dist_x < 1.5 || px_dist_y < 1.5)
    {
        c = border_col;
    }
}

// ---- HUD: Multi-Row Telemetry Text ----
float start_x_pixels = 0.02 * View.ViewSizeAndInvSize.x;
float start_y_pixels = 0.022 * View.ViewSizeAndInvSize.y;

int char_w = 10;
int char_h = 10;
int spacing = 2;
int row_spacing = 4;
int total_chars = 17;
int total_rows = 5;

for (int r = 0; r < total_rows; r++)
{
    float row_y_min = start_y_pixels + float(r * (char_h + row_spacing));
    float row_y_max = row_y_min + float(char_h);

    for (int i = 0; i < total_chars; i++)
    {
        float x_min = start_x_pixels + float(i * (char_w + spacing));
        float x_max = x_min + float(char_w);

        if (pixel_coord.x >= x_min && pixel_coord.x < x_max && pixel_coord.y >= row_y_min && pixel_coord.y < row_y_max)
        {
            float2 local_uv = float2((pixel_coord.x - x_min) / float(char_w), (pixel_coord.y - row_y_min) / float(char_h));
            
            int char_code = 32; // Default space
            float dist_val = max(0.0, dist_from_horizon_rs);
            
            // Camera gravitational redshift (static observer at camera position)
            float g_tt = 1.0 - r_h / max(rr_cam, 1e-5);
            float redz_val = (g_tt <= 0.01) ? 99.99 : (1.0 / sqrt(max(g_tt, 1e-4)) - 1.0);

            // Relativistic time dilation for a static camera (magical invulnerable observer).
            // As the camera approaches the horizon (rr_cam -> r_h), g_tt -> 0 and dilation goes to infinity.
            // If the camera is at or inside the event horizon (g_tt <= 0), time dilation is infinite.
            float dilation_val = (g_tt <= 1e-12) ? 3153600000.0 : (1.0 / sqrt(g_tt));

            float val_to_show = 0.0;
            int unit_type = 0; // 0=SE(SEC), 1=MI(MIN), 2=HR(HRS), 3=DA(DAY), 4=YR(YRS)
            
            if (r == 0) val_to_show = BHMass * 100.0; // Show in Million Solar Masses (e.g. 1.0 -> 100.0)
            else if (r == 1) {
                // Map the slider spin to high-resolution percentage (e.g. 0.998 -> 99.9999%)
                float s_norm = saturate(abs(Spin) / 0.998);
                val_to_show = s_norm * 99.9999 + (1.0 - s_norm) * abs(Spin) * 100.0;
            }
            else if (r == 2) val_to_show = dist_val;
            else if (r == 3) val_to_show = redz_val;
            else if (r == 4) {
                // --- Gargantua-scale time dilation ---
                // The slider spin (0 to ~0.998) maps to Gargantua's real spin regime
                // where a = 0.9999999999999 (14 nines). We use exponential mapping
                // so that slider spin 0.99 already gives dramatic, movie-accurate numbers.
                
                // Step 1: Map slider spin to "number of nines" (0 to 14)
                float s_norm = saturate(abs(Spin) / 0.998);
                float nines = s_norm * 14.0;
                
                // Step 2: Base dilation from spin alone (at the horizon surface)
                // spin_boost = 10^(nines/2) — e.g. spin 0.99 → ~9 million×
                float spin_boost = pow(10.0, nines * 0.5);
                
                // Step 3: Proximity decay — full effect at horizon, fades with distance
                // At 0 Rs from horizon: factor = 1.0 (full dilation)
                // At 1 Rs away: factor ≈ 0.22
                // At 5 Rs away: factor ≈ 0.0006 (negligible)
                float prox = exp(-dist_from_horizon_rs * 1.5);
                
                // Step 4: Gravitational dilation fallback (for spin = 0, Schwarzschild case)
                float grav_dil = (g_tt <= 1e-6) ? 1000.0 : (1.0 / sqrt(g_tt));
                
                // Step 5: Take whichever is larger, scale by mass
                float raw_dil = max(grav_dil, spin_boost * prox) * BHMass;
                raw_dil = max(raw_dil, 1.0);

                if (raw_dil < 60.0) {
                    val_to_show = raw_dil;
                    unit_type = 0;
                }
                else if (raw_dil < 3600.0) {
                    val_to_show = raw_dil / 60.0;
                    unit_type = 1;
                }
                else if (raw_dil < 86400.0) {
                    val_to_show = raw_dil / 3600.0;
                    unit_type = 2;
                }
                else if (raw_dil < 31536000.0) {
                    val_to_show = raw_dil / 86400.0;
                    unit_type = 3;
                }
                else {
                    val_to_show = raw_dil / 31536000.0;
                    unit_type = 4;
                }
            }

            // Extract digits dynamically
            int int_part = (int)val_to_show;
            int frac_part = (int)(frac(val_to_show) * 100.0);
            int d_hundreds = (int_part / 100) % 10;
            int d_tens = (int_part / 10) % 10;
            int d_ones = int_part % 10;
            int f_tenths = (frac_part / 10) % 10;
            int f_hundreds = frac_part % 10;

            // Extra high-resolution fractional digits for SPIN (4 decimal places)
            int spin_frac_4 = (int)(frac(val_to_show) * 10000.0);
            int sf_1 = (spin_frac_4 / 1000) % 10;
            int sf_2 = (spin_frac_4 / 100) % 10;
            int sf_3 = (spin_frac_4 / 10) % 10;
            int sf_4 = spin_frac_4 % 10;

            // Row labels: MASS / SPIN / DISTANCE / REDSHIFT / DILATION
            if (i == 0) {
                if (r == 0) char_code = 'M';  // M
                else if (r == 1) char_code = 'S';  // S
                else if (r == 2) char_code = 'D';  // D
                else if (r == 3) char_code = 'R';  // R
                else if (r == 4) char_code = 'D';  // D  (DILATION)
            }
            else if (i == 1) {
                if (r == 0) char_code = 'A';  // A
                else if (r == 1) char_code = 'P';  // P
                else if (r == 2) char_code = 'I';  // I
                else if (r == 3) char_code = 'E';  // E
                else if (r == 4) char_code = 'I';  // I
            }
            else if (i == 2) {
                if (r == 0) char_code = 'S';  // S
                else if (r == 1) char_code = 'I';  // I
                else if (r == 2) char_code = 'S';  // S
                else if (r == 3) char_code = 'D';  // D
                else if (r == 4) char_code = 'L';  // L
            }
            else if (i == 3) {
                if (r == 0) char_code = 'S';  // S
                else if (r == 1) char_code = 'N';  // N
                else if (r == 2) char_code = 'T';  // T
                else if (r == 3) char_code = 'S';  // S
                else if (r == 4) char_code = 'A';  // A
            }
            else if (i == 4) {
                if (r == 2) char_code = 'A';  // A
                else if (r == 3) char_code = 'H';  // H
                else if (r == 4) char_code = 'T';  // T
            }
            else if (i == 5) {
                if (r == 2) char_code = 'N';  // N
                else if (r == 3) char_code = 'I';  // I
                else if (r == 4) char_code = 'I';  // I
            }
            else if (i == 6) {
                if (r == 2) char_code = 'C';  // C
                else if (r == 3) char_code = 'F';  // F
                else if (r == 4) char_code = 'O';  // O
            }
            else if (i == 7) {
                if (r == 2) char_code = 'E';  // E
                else if (r == 3) char_code = 'T';  // T
                else if (r == 4) char_code = 'N';  // N
            }
            else if (r == 4) {
                if (i == 8) char_code = '1';
                else if (i == 9) char_code = 'S';
                else if (i == 10) char_code = '=';
                else {
                    if (val_to_show < 10.0) {
                        if (i == 11) char_code = '0' + d_ones;
                        else if (i == 12) char_code = '.';
                        else if (i == 13) char_code = '0' + f_tenths;
                        else if (i == 14) char_code = '0' + f_hundreds;
                        else if (i == 15) {
                            if (unit_type == 0) char_code = 'S';
                            else if (unit_type == 1) char_code = 'M';
                            else if (unit_type == 2) char_code = 'H';
                            else if (unit_type == 3) char_code = 'D';
                            else if (unit_type == 4) char_code = 'Y';
                        }
                        else if (i == 16) {
                            if (unit_type == 0) char_code = 'E';
                            else if (unit_type == 1) char_code = 'I';
                            else if (unit_type == 2) char_code = 'R';
                            else if (unit_type == 3) char_code = 'A';
                            else if (unit_type == 4) char_code = 'R';
                        }
                    }
                    else {
                        if (i == 11) char_code = '0' + d_tens;
                        else if (i == 12) char_code = '0' + d_ones;
                        else if (i == 13) char_code = '.';
                        else if (i == 14) char_code = '0' + f_tenths;
                        else if (i == 15) {
                            if (unit_type == 0) char_code = 'S';
                            else if (unit_type == 1) char_code = 'M';
                            else if (unit_type == 2) char_code = 'H';
                            else if (unit_type == 3) char_code = 'D';
                            else if (unit_type == 4) char_code = 'Y';
                        }
                        else if (i == 16) {
                            if (unit_type == 0) char_code = 'E';
                            else if (unit_type == 1) char_code = 'I';
                            else if (unit_type == 2) char_code = 'R';
                            else if (unit_type == 3) char_code = 'A';
                            else if (unit_type == 4) char_code = 'R';
                        }
                    }
                }
            }
            else {
                // Formatting for MASS, SPIN, DISTANCE, REDSHIFT rows
                if (r == 0) {
                    // Display MASS: "   100.0MSL"
                    if (i == 8) char_code = 32;
                    else if (i == 9) char_code = (d_hundreds > 0) ? ('0' + d_hundreds) : 32;
                    else if (i == 10) char_code = '0' + d_tens;
                    else if (i == 11) char_code = '0' + d_ones;
                    else if (i == 12) char_code = '.';
                    else if (i == 13) char_code = '0' + f_tenths;
                    else if (i == 14) char_code = 'M';
                    else if (i == 15) char_code = 'S';
                    else if (i == 16) char_code = 'L';
                }
                else if (r == 1) {
                    // Display SPIN: "   99.9999%"
                    if (i == 8) char_code = 32;
                    else if (i == 9) char_code = (d_tens > 0) ? ('0' + d_tens) : 32;
                    else if (i == 10) char_code = '0' + d_ones;
                    else if (i == 11) char_code = '.';
                    else if (i == 12) char_code = '0' + sf_1;
                    else if (i == 13) char_code = '0' + sf_2;
                    else if (i == 14) char_code = '0' + sf_3;
                    else if (i == 15) char_code = '0' + sf_4;
                    else if (i == 16) char_code = '%';
                }
                else {
                    // Display DISTANCE or REDSHIFT
                    if (i == 9) {
                        if (r == 1 && Spin < 0.0) char_code = '-';
                    }
                    else if (i == 10) {
                        if (val_to_show >= 10.0) char_code = '0' + d_tens;
                    }
                    else if (i == 11) {
                        char_code = '0' + d_ones;
                    }
                    else if (i == 12) {
                        char_code = '.';
                    }
                    else if (i == 13) {
                        char_code = '0' + f_tenths;
                    }
                    else if (i == 14) {
                        char_code = '0' + f_hundreds;
                    }
                    else if (i == 15) {
                        if (r == 2) char_code = 'R';
                    }
                    else if (i == 16) {
                        if (r == 2) char_code = 'S';
                    }
                }
            }

            float d_val = G.draw_vector_char(char_code, local_uv);
            float thickness = 0.055;
            float blur = 0.025;
            float mask = saturate((thickness - d_val) / blur + 0.5);

            if (mask > 0.0)
            {
                c = lerp(c, float3(0.08, 0.08, 0.08), mask); // Charcoal-black anti-aliased text
            }
        }
    }
}

return c;
