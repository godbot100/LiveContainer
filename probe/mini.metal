#include <metal_stdlib>
using namespace metal;
struct B { float4 a; float4 m134; };
fragment float4 mini(constant B& cb [[buffer(0)]])
{
    float _386 = precise::clamp(cb.m134.z * as_type<float>(0x7f800000u /* inf */), 0.0, 1.0);
    float _392 = ((!(cb.m134.z <= 0.0)) && (abs(cb.m134.z) > 9.9999997473787516355514526367188e-06)) ? (1.0 - _386) : _386;
    return float4(_392, _386, 0.0, 1.0);
}
