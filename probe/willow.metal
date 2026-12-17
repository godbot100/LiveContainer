#pragma clang diagnostic ignored "-Wmissing-prototypes"

#include <metal_stdlib>
#include <simd/simd.h>

using namespace metal;

template<typename T>
[[clang::optnone]] T spvFMul(T l, T r)
{
    return fma(l, r, T(-0.0));
}

template<typename T, int Cols, int Rows>
[[clang::optnone]] vec<T, Cols> spvFMulVectorMatrix(vec<T, Rows> v, matrix<T, Cols, Rows> m)
{
    vec<T, Cols> res = vec<T, Cols>(T(-0.0));
    for (uint i = Rows; i > 0; --i)
    {
        vec<T, Cols> tmp(0);
        for (uint j = 0; j < Cols; ++j)
        {
            tmp[j] = m[j][i - 1];
        }
        res = fma(tmp, vec<T, Cols>(v[i - 1]), res);
    }
    return res;
}

template<typename T, int Cols, int Rows>
[[clang::optnone]] vec<T, Rows> spvFMulMatrixVector(matrix<T, Cols, Rows> m, vec<T, Cols> v)
{
    vec<T, Rows> res = vec<T, Rows>(T(-0.0));
    for (uint i = Cols; i > 0; --i)
    {
        res = fma(m[i - 1], vec<T, Rows>(v[i - 1]), res);
    }
    return res;
}

template<typename T, int LCols, int LRows, int RCols, int RRows>
[[clang::optnone]] matrix<T, RCols, LRows> spvFMulMatrixMatrix(matrix<T, LCols, LRows> l, matrix<T, RCols, RRows> r)
{
    static_assert(LCols == RRows, "column-row configuration mismatch");
    matrix<T, RCols, LRows> res;
    for (uint i = 0; i < RCols; i++)
    {
        vec<T, LRows> tmp(T(-0.0));
        for (uint j = 0; j < LCols; j++)
        {
            tmp = fma(vec<T, LRows>(r[i][j]), l[j], tmp);
        }
        res[i] = tmp;
    }
    return res;
}

struct cb0_buf
{
    uint4 _m0;
    uint4 _m1;
    uint4 _m2;
    uint4 _m3;
    uint4 _m4;
    uint4 _m5;
    uint4 _m6;
    uint4 _m7;
    uint4 _m8;
    uint4 _m9;
    uint4 _m10;
    uint4 _m11;
    uint4 _m12;
    uint4 _m13;
    uint4 _m14;
    uint4 _m15;
    uint4 _m16;
    uint4 _m17;
    uint4 _m18;
    uint4 _m19;
    uint4 _m20;
    uint4 _m21;
    uint4 _m22;
    uint4 _m23;
    uint4 _m24;
    uint4 _m25;
    uint4 _m26;
    uint4 _m27;
    uint4 _m28;
    uint4 _m29;
    uint4 _m30;
    uint4 _m31;
    uint4 _m32;
    uint4 _m33;
    uint4 _m34;
    uint4 _m35;
    uint4 _m36;
    uint4 _m37;
    uint4 _m38;
    uint4 _m39;
    float4 _m40;
    float4 _m41;
    float4 _m42;
    float4 _m43;
    uint4 _m44;
    uint4 _m45;
    uint4 _m46;
    uint4 _m47;
    uint4 _m48;
    uint4 _m49;
    uint4 _m50;
    uint4 _m51;
    uint4 _m52;
    uint4 _m53;
    uint4 _m54;
    uint4 _m55;
    uint4 _m56;
    uint4 _m57;
    uint4 _m58;
    uint4 _m59;
    uint4 _m60;
    uint4 _m61;
    uint4 _m62;
    uint4 _m63;
    uint4 _m64;
    uint4 _m65;
    uint4 _m66;
    uint4 _m67;
    uint4 _m68;
    uint4 _m69;
    uint4 _m70;
    uint4 _m71;
    uint4 _m72;
    uint4 _m73;
    uint4 _m74;
    uint4 _m75;
    uint4 _m76;
    uint4 _m77;
    uint4 _m78;
    uint4 _m79;
    uint4 _m80;
    uint4 _m81;
    uint4 _m82;
    uint4 _m83;
    uint4 _m84;
    uint4 _m85;
    uint4 _m86;
    uint4 _m87;
    uint4 _m88;
    uint4 _m89;
    uint4 _m90;
    uint4 _m91;
    uint4 _m92;
    uint4 _m93;
    uint4 _m94;
    uint4 _m95;
    uint4 _m96;
    uint4 _m97;
    uint4 _m98;
    uint4 _m99;
    uint4 _m100;
    uint4 _m101;
    uint4 _m102;
    uint4 _m103;
    uint4 _m104;
    uint4 _m105;
    uint4 _m106;
    uint4 _m107;
    uint4 _m108;
    uint4 _m109;
    uint4 _m110;
    uint4 _m111;
    uint4 _m112;
    uint4 _m113;
    uint4 _m114;
    uint4 _m115;
    uint4 _m116;
    uint4 _m117;
    float4 _m118;
    uint4 _m119;
    uint4 _m120;
    float2 _m121;
    uint2 _m122;
    uint2 _m123;
    float2 _m124;
    uint4 _m125;
    uint4 _m126;
    uint4 _m127;
    uint4 _m128;
    uint4 _m129;
    uint4 _m130;
    uint4 _m131;
    uint4 _m132;
    float4 _m133;
    float4 _m134;
    float4 _m135;
    float4 EchoViewPad[21];
    float4 EchoSkyLightColor;
    float4 EchoSkySH[7];
};

struct cb1_buf
{
    uint4 _m0;
    uint4 _m1;
    uint4 _m2;
    uint4 _m3;
    uint4 _m4;
    uint4 _m5;
    uint4 _m6;
    uint4 _m7;
    uint4 _m8;
    float4 _m9;
    float2 _m10;
    uint2 _m11;
    float4 _m12;
};

struct cb2_buf
{
    uint4 EchoUnused2;
};

struct Main_00000fe0_46d00de7_out
{
    float4 SV_Target;
    float4 SV_Target1;
    float4 SV_Target2;
    float4 SV_Target3;
    float4 SV_Target4;
    float4 SV_Target5;
};

struct Main_00000fe0_46d00de7_in
{
    float4 TEXCOORD10 [[user(locn0), centroid_perspective]];
    float4 TEXCOORD11 [[user(locn1), centroid_perspective]];
    float4 TEXCOORD [[user(locn2)]];
    float4 TEXCOORD1 [[user(locn3)]];
    float4 VELOCITY_PREV_POS [[user(locn4)]];
    float4 EchoFog [[user(locn6)]];
};

static inline __attribute__((always_inline))
float dp2_f32(float2 a, float2 b)
{
    return fma(a.y, b.y, spvFMul(a.x, b.x));
}

static inline __attribute__((always_inline))
float dp3_f32(float3 a, float3 b)
{
    return fma(a.z, b.z, fma(a.y, b.y, spvFMul(a.x, b.x)));
}

static inline __attribute__((always_inline))
void EchoMask(constant cb2_buf& cb2, Main_00000fe0_46d00de7_in in, constant cb0_buf& cb0, constant cb1_buf& cb1, texture2d<float> t0, texture2d<float> t1, texture2d<float> t2, texture2d<float> t3, texture2d<float> t4, sampler s0, sampler s1, sampler s2, sampler s3, sampler s4, float4 gl_FragCoord, bool gl_FrontFacing)
{
    if ((t2.sample(s2, float2(in.TEXCOORD.x, in.TEXCOORD.y), bias(cb0._m135.x)).x - 0.33329999446868896484375) < 0.0)
    {
        discard_fragment();
    }
}

static inline __attribute__((always_inline))
Main_00000fe0_46d00de7_out EchoMaterial(constant cb2_buf& cb2, Main_00000fe0_46d00de7_in in, constant cb0_buf& cb0, constant cb1_buf& cb1, texture2d<float> t0, texture2d<float> t1, texture2d<float> t2, texture2d<float> t3, texture2d<float> t4, sampler s0, sampler s1, sampler s2, sampler s3, sampler s4, float4 gl_FragCoord, bool gl_FrontFacing)
{
    Main_00000fe0_46d00de7_out out = {};
    float4 _157 = t3.sample(s3, float2(precise::clamp((cb1._m10.x + 153000.0) * 3.265831082899239845573902130127e-06, 0.0, 1.0), precise::clamp((cb1._m10.y + 153000.0) * 3.265831082899239845573902130127e-06, 0.0, 1.0)));
    float2 _196 = float2(in.TEXCOORD.x, in.TEXCOORD.y);
    float4 _202 = t0.sample(s0, _196, bias(cb0._m135.x));
    float _205 = fma(_202.x, 2.0, -1.0);
    float _206 = fma(_202.y, 2.0, -1.0);
    float2 _213 = float2(_205, _206);
    float _217 = sqrt(precise::max(1.0 - dp2_f32(_213, _213), 0.0));
    float _228 = (gl_FrontFacing ? 1.0 : (-1.0)) * (cb0._m133.w * cb1._m9.w);
    float _229 = fma(_217, in.TEXCOORD11.x, fma(fma(in.TEXCOORD11.y, in.TEXCOORD10.z, -(in.TEXCOORD10.y * in.TEXCOORD11.z)) * in.TEXCOORD11.w, _206, _205 * in.TEXCOORD10.x)) * _228;
    float _230 = fma(_217, in.TEXCOORD11.y, fma(fma(in.TEXCOORD11.z, in.TEXCOORD10.x, -(in.TEXCOORD10.z * in.TEXCOORD11.x)) * in.TEXCOORD11.w, _206, _205 * in.TEXCOORD10.y)) * _228;
    float _231 = fma(_217, in.TEXCOORD11.z, fma(fma(in.TEXCOORD11.x, in.TEXCOORD10.y, -(in.TEXCOORD10.x * in.TEXCOORD11.y)) * in.TEXCOORD11.w, _206, _205 * in.TEXCOORD10.z)) * _228;
    float3 _232 = float3(_229, _230, _231);
    float _233 = dp3_f32(_232, _232);
    float _235 = rsqrt(_233);
    float _236 = _229 * _235;
    float _237 = _230 * _235;
    float _238 = _231 * _235;
    float _243 = precise::max((precise::clamp(_231 / sqrt(_233), 0.0, 1.0) - 0.20000000298023223876953125) * precise::clamp(fma(precise::clamp(fma(_157.w, 15.0, -0.039999999105930328369140625), 0.0, 1.0), 17.0, -8.0), 0.0, 1.0), 0.0);
    out.SV_Target1.x = fma(_236, 0.5, 0.5);
    out.SV_Target1.y = fma(_237, 0.5, 0.5);
    out.SV_Target1.z = fma(_238, 0.5, 0.5);
    float _300 = fma(gl_FragCoord.z, cb0._m42.w, fma(gl_FragCoord.y, cb0._m41.w, gl_FragCoord.x * cb0._m40.w)) + cb0._m43.w;
    float _304 = -((fma(gl_FragCoord.z, cb0._m42.x, fma(gl_FragCoord.y, cb0._m41.x, gl_FragCoord.x * cb0._m40.x)) + cb0._m43.x) / _300);
    float _305 = -((fma(gl_FragCoord.z, cb0._m42.y, fma(gl_FragCoord.y, cb0._m41.y, gl_FragCoord.x * cb0._m40.y)) + cb0._m43.y) / _300);
    float _306 = -((fma(gl_FragCoord.z, cb0._m42.z, fma(gl_FragCoord.y, cb0._m41.z, gl_FragCoord.x * cb0._m40.z)) + cb0._m43.z) / _300);
    float3 _307 = float3(_304, _305, _306);
    float _309 = rsqrt(dp3_f32(_307, _307));
    float _321 = exp2(log2(1.0 - precise::clamp(dp3_f32(float3(_304 * _309, _305 * _309, _306 * _309), float3(_228 * _236, _228 * _237, _228 * _238)), 0.0, 1.0)) * 0.001000000047497451305389404296875) + 1.0;
    float4 _325 = t1.sample(s1, _196, bias(cb0._m135.x));
    float _329 = _321 * _325.x;
    float _330 = _321 * _325.y;
    float _331 = _321 * _325.z;
    float4 _335 = t2.sample(s2, _196, bias(cb0._m135.x));
    float _336 = _335.y;
    float _337 = fma(_336, -0.14999997615814208984375, 1.0);
    out.SV_Target5.x = sqrt(precise::clamp(((_329 * _336) * in.TEXCOORD1.z) * 0.550000011920928955078125, 0.0, 1.0));
    out.SV_Target5.y = sqrt(precise::clamp(((_330 * _336) * in.TEXCOORD1.z) * 0.550000011920928955078125, 0.0, 1.0));
    out.SV_Target5.z = sqrt(precise::clamp(((_331 * _336) * in.TEXCOORD1.z) * 0.550000011920928955078125, 0.0, 1.0));
    float _368 = fma(_337, _329, _243 * fma(-_329, _337, 0.699999988079071044921875));
    float _369 = fma(_337, _330, _243 * fma(-_330, _337, 0.699999988079071044921875));
    float _370 = fma(_337, _331, _243 * fma(-_331, _337, 0.699999988079071044921875));
    out.SV_Target5.w = precise::clamp(fma(_336, -0.60000002384185791015625, 1.0), 0.0, 1.0);
    float _386 = precise::clamp(cb0._m134.z * as_type<float>(0x7f800000u /* inf */), 0.0, 1.0);
    float _392 = ((!(cb0._m134.z <= 0.0)) && (abs(cb0._m134.z) > 9.9999997473787516355514526367188e-06)) ? (1.0 - _386) : _386;
    out.SV_Target.x = precise::max((fma(1.0 - _368, 0.20000000298023223876953125, _368) * 0.07080078125) * _392, 0.0);
    out.SV_Target.y = precise::max((fma(1.0 - _369, 0.20000000298023223876953125, _369) * 0.117031574249267578125) * _392, 0.0);
    out.SV_Target.z = precise::max((fma(1.0 - _370, 0.20000000298023223876953125, _370) * 0.453125) * _392, 0.0);
    out.SV_Target.w = 0.0;
    out.SV_Target1.w = cb1._m12.x;
    out.SV_Target2.x = 0.0;
    out.SV_Target2.w = 0.14901961386203765869140625;
    float4 _411 = t4.sample(s4, _196, bias(cb0._m135.x));
    float _414 = precise::clamp(_411.x, 0.0, 1.0);
    out.SV_Target2.y = _414;
    out.SV_Target2.z = precise::clamp(_411.z, 0.0, 1.0);
    float _420 = dp3_f32(float3(_414 * 0.07999999821186065673828125), float3(0.300000011920928955078125, 0.589999973773956298828125, 0.10999999940395355224609375));
    out.SV_Target3.w = precise::max(fma(_420, 2.755199909210205078125, fma(_420, -4.79510021209716796875, fma(_420, 2.040400028228759765625, -0.3323999941349029541015625))) + 1.3320000171661376953125, 1.0);
    out.SV_Target3.x = precise::clamp(fma(_392, _368 * (-0.464599609375), _368), 0.0, 1.0);
    out.SV_Target3.y = precise::clamp(fma(_392, _369 * (-0.4414842128753662109375), _369), 0.0, 1.0);
    out.SV_Target3.z = precise::clamp(fma(_392, _370 * (-0.2734375), _370), 0.0, 1.0);
    float _453 = 1.0 / gl_FragCoord.w;
    out.SV_Target4.x = fma(((((fma(gl_FragCoord.x - cb0._m121.x, cb0._m124.x, -0.5) * _453) * 2.0) / _453) - cb0._m118.x) + (cb0._m118.z - (in.VELOCITY_PREV_POS.x / in.VELOCITY_PREV_POS.w)), 0.2495000064373016357421875, 0.49999237060546875) * in.VELOCITY_PREV_POS.z;
    out.SV_Target4.y = fma(((((fma(gl_FragCoord.y - cb0._m121.y, cb0._m124.y, -0.5) * _453) * (-2.0)) / _453) - cb0._m118.y) + (cb0._m118.w - (in.VELOCITY_PREV_POS.y / in.VELOCITY_PREV_POS.w)), 0.2495000064373016357421875, 0.49999237060546875) * in.VELOCITY_PREV_POS.z;
    out.SV_Target4.z = 0.0;
    out.SV_Target4.w = 0.0;
    return out;
}


struct EchoSun_buf
{
    float4 Color;
    packed_float3 Direction;
    float ShadowTransition;
};

struct Main_0000389c_e6553f38_out
{
    float4 FragColor0 [[color(0)]];
};

fragment Main_0000389c_e6553f38_out Main_0000389c_e6553f38(constant cb2_buf& cb2 [[buffer(2)]], Main_00000fe0_46d00de7_in in [[stage_in]], constant cb0_buf& cb0 [[buffer(0)]], constant cb1_buf& cb1 [[buffer(1)]], texture2d<float> t0 [[texture(0)]], texture2d<float> t1 [[texture(1)]], texture2d<float> t2 [[texture(2)]], texture2d<float> t3 [[texture(3)]], texture2d<float> t4 [[texture(4)]], sampler s0 [[sampler(0)]], sampler s1 [[sampler(1)]], sampler s2 [[sampler(2)]], sampler s3 [[sampler(3)]], sampler s4 [[sampler(4)]], float4 gl_FragCoord [[position]], bool gl_FrontFacing [[front_facing]], constant EchoSun_buf& EchoSun [[buffer(3)]])
{
    EchoMask(cb2, in, cb0, cb1, t0, t1, t2, t3, t4, s0, s1, s2, s3, s4, gl_FragCoord, gl_FrontFacing);
    Main_00000fe0_46d00de7_out g = EchoMaterial(cb2, in, cb0, cb1, t0, t1, t2, t3, t4, s0, s1, s2, s3, s4, gl_FragCoord, gl_FrontFacing);
    float3 EchoN = normalize(fma(g.SV_Target1.xyz, float3(2.0), float3(-1.0)));
    float3 EchoBase = g.SV_Target3.xyz;
    float EchoMetallic = g.SV_Target2.x;
    float EchoRoughness = g.SV_Target2.z;
    float3 EchoSpecular = mix(float3(0.08 * g.SV_Target2.y), EchoBase, float3(EchoMetallic));
    float3 EchoDiffuse = EchoBase - (EchoBase * EchoMetallic);
    float4 EchoHere = (gl_FragCoord.x * cb0._m40) + (gl_FragCoord.y * cb0._m41) + (gl_FragCoord.z * cb0._m42) + cb0._m43;
    float3 EchoV = normalize((as_type<float4>(cb0._m60)).xyz - (EchoHere.xyz / EchoHere.w));
    float EchoNoV = max(dot(EchoN, EchoV), 0.0);
    float4 EchoR4 = (EchoRoughness * float4(-1.0, -0.0275, -0.572, 0.022)) + float4(1.0, 0.0425, 1.04, -0.04);
    float EchoA004 = (min(EchoR4.x * EchoR4.x, exp2(-9.28 * EchoNoV)) * EchoR4.x) + EchoR4.y;
    float2 EchoAB = (float2(-1.04, 1.04) * EchoA004) + EchoR4.zw;
    EchoAB.y *= clamp(50.0 * EchoSpecular.y, 0.0, 1.0);
    float3 EchoEnv = (EchoSpecular * EchoAB.x) + float3(EchoAB.y);
    float4 EchoR = float4(reflect(-EchoV, EchoN), 1.0);
    float3 EchoGlow = max(float3(dot(cb0.EchoSkySH[0], EchoR), dot(cb0.EchoSkySH[1], EchoR), dot(cb0.EchoSkySH[2], EchoR)), float3(0.0)) * cb0.EchoSkyLightColor.xyz;
    float4 EchoN4 = float4(EchoN, 1.0);
    float3 EchoSky = max(float3(dot(cb0.EchoSkySH[0], EchoN4), dot(cb0.EchoSkySH[1], EchoN4), dot(cb0.EchoSkySH[2], EchoN4)), float3(0.0)) * cb0.EchoSkyLightColor.xyz;
    float EchoNoL = max(dot(EchoN, float3(EchoSun.Direction)), 0.0);
    float3 EchoColor = max(g.SV_Target.xyz, float3(0.0)) + (EchoDiffuse * (EchoSky + (EchoSun.Color.xyz * EchoNoL))) + (EchoEnv * EchoGlow);
    EchoColor = (EchoColor * in.EchoFog.w) + in.EchoFog.xyz;
    Main_0000389c_e6553f38_out out = {};
    out.FragColor0 = float4(EchoColor, 1.0 / gl_FragCoord.w);
    return out;
}
