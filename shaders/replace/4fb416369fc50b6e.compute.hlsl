// 4fb416369fc50b6e, compute: GPU Meshlet Culling (64 meshlets/group: cone backface + frustum + Hi-Z pyramid).
// Runs 3x/frame on the async compute queue (0.40-0.60 ms/frame), directly on the critical path of graphics waits.
//
// Interface (matches translation 1:1):
// - b0, space0: UserData (12 dwords): ud[1].x = tab0, ud[1].y = baseGroup, ud[1].z = packedStrideFlags, ud[2].y = groupBase (Other(260))
// - t252, space1: descriptor table slot lists
// - t253, space1: per-slot raw buffer view byte shifts
// - t255, space1: per-slot buffer strides (0 => CBuffer, non-zero => ByteAddressBuffer)
// - NumThreads(64, 1, 1)
//
// Verified win in exp5-4fb4-prof: -16% in static_city (0.397 -> 0.332 ms), -25% in city_drive (0.596 -> 0.447 ms).

cbuffer UserData : register(b0, space0)
{
    uint4 ud[3];
};

ByteAddressBuffer t_tables  : register(t252, space1);
ByteAddressBuffer t_shifts  : register(t253, space1);
ByteAddressBuffer t_strides : register(t255, space1);

struct MatCB
{
    float4 rows[4096];
};

struct HeaderCB
{
    uint4 d[1];
};

static const uint VIEW_TITLE_LIMIT = 606782u;
static const uint HEAP_VIEW_SLOT   = 606783u;
static const uint NULL_VIEW_SLOT   = 999999u;
static const uint SHIFT_MAX_SLOT   = 2097151u;
static const uint RAW_MAX_OFFSET   = 2147483584u;

uint table_word(uint t0, uint entryByteOff)
{
    return t_tables.Load(t0 + entryByteOff);
}

uint raw_shift_of(uint w)
{
    return ((w >> 31u) != 0u) ? (w << 4u) : t_shifts.Load(min(w, SHIFT_MAX_SLOT) << 2u);
}

uint raw_off(uint baseOff, uint off)
{
    uint sum = baseOff + off;
    return min((sum < baseOff) ? off : sum, RAW_MAX_OFFSET);
}

ByteAddressBuffer open_raw_word(uint w, out uint baseOff)
{
    bool hi = (w >> 31u) != 0u;
    baseOff = hi ? (w << 4u) : t_shifts.Load(min(w, SHIFT_MAX_SLOT) << 2u);
    uint slot = min(hi ? HEAP_VIEW_SLOT : w, NULL_VIEW_SLOT);
    return ResourceDescriptorHeap[slot];
}

ByteAddressBuffer open_cbv_word(uint w, out uint baseOff)
{
    bool hi = (w >> 31u) != 0u;
    baseOff = hi ? (w << 4u) : 0u;
    uint slot = min(hi ? HEAP_VIEW_SLOT : w, NULL_VIEW_SLOT);
    return ResourceDescriptorHeap[slot];
}

bool test_frustum(ByteAddressBuffer camCB, uint camBase, float3 center, float radius)
{
    if (radius <= 0.0f)
        return false;

    float3 v0 = asfloat(camCB.Load3(camBase + 0u));
    float3 v1 = asfloat(camCB.Load3(camBase + 16u));
    float3 v2 = asfloat(camCB.Load3(camBase + 32u));
    float3 v3 = asfloat(camCB.Load3(camBase + 48u));
    float3 vp = v0 * center.x + v1 * center.y + v2 * center.z + v3;

    float4 p0 = asfloat(camCB.Load4(camBase + 64u));
    float4 p1 = asfloat(camCB.Load4(camBase + 80u));
    float4 p2 = asfloat(camCB.Load4(camBase + 96u));
    float4 p3 = asfloat(camCB.Load4(camBase + 112u));

    float4 vp4 = float4(vp, 1.0f);
    float negR = -radius;

    float4 pl;
    pl = float4(p0.w + p0.x, p1.w + p1.x, p2.w + p2.x, p3.w + p3.x);
    if (dot(pl, vp4) * rsqrt(dot(pl, pl)) < negR) return false;

    pl = float4(p0.w - p0.x, p1.w - p1.x, p2.w - p2.x, p3.w - p3.x);
    if (dot(pl, vp4) * rsqrt(dot(pl, pl)) < negR) return false;

    pl = float4(p0.w - p0.y, p1.w - p1.y, p2.w - p2.y, p3.w - p3.y);
    if (dot(pl, vp4) * rsqrt(dot(pl, pl)) < negR) return false;

    pl = float4(p0.w + p0.y, p1.w + p1.y, p2.w + p2.y, p3.w + p3.y);
    if (dot(pl, vp4) * rsqrt(dot(pl, pl)) < negR) return false;

    return true;
}

bool test_hiz(
    ByteAddressBuffer camCB, uint camBase,
    ByteAddressBuffer screenBuf, uint screenBase,
    Texture2D<float4> hizTex,
    float3 center, float radius)
{
    float4 m0 = asfloat(camCB.Load4(camBase + 352u));
    float4 m1 = asfloat(camCB.Load4(camBase + 368u));
    float4 m2 = asfloat(camCB.Load4(camBase + 384u));
    float4 m3 = asfloat(camCB.Load4(camBase + 400u));

    float3 bmin = center - radius;
    float3 bmax = center + radius;

    float4 cx0 = m0 * bmin.x + m3;
    float4 cx1 = m0 * bmax.x + m3;
    float4 dy0 = m1 * bmin.y;
    float4 dy1 = m1 * bmax.y;
    float4 dz0 = m2 * bmin.z;
    float4 dz1 = m2 * bmax.z;

    float4 c[8];
    c[0] = cx0 + dy0 + dz0;
    c[1] = cx1 + dy0 + dz0;
    c[2] = cx0 + dy1 + dz0;
    c[3] = cx1 + dy1 + dz0;
    c[4] = cx0 + dy0 + dz1;
    c[5] = cx1 + dy0 + dz1;
    c[6] = cx0 + dy1 + dz1;
    c[7] = cx1 + dy1 + dz1;

    float maxZ = -1.0f;
    float invW[8];
    [unroll]
    for (int i = 0; i < 8; ++i)
    {
        invW[i] = rcp(c[i].w);
        float z = (c[i].z <= c[i].w) ? (c[i].z * invW[i]) : 1.0f;
        maxZ = max(maxZ, z);
    }

    if (maxZ >= 1.0f)
        return true;

    float minX = 1.0f, maxX = -1.0f;
    float minY = 1.0f, maxY = -1.0f;
    [unroll]
    for (int j = 0; j < 8; ++j)
    {
        float x = c[j].x * invW[j];
        float y = c[j].y * invW[j];
        minX = min(minX, x);
        maxX = max(maxX, x);
        minY = min(minY, y);
        maxY = max(maxY, y);
    }

    float2 screenWH = asfloat(screenBuf.Load2(screenBase + 68u));
    float hizW = exp2(floor(log2(screenWH.x * 0.5f)));
    float hizH = exp2(floor(log2(screenWH.y * 0.5f)));

    float u0 = mad(minX,  0.5f, 0.5f);
    float u1 = mad(maxX,  0.5f, 0.5f);
    float v0 = mad(maxY, -0.5f, 0.5f);
    float v1 = mad(minY, -0.5f, 0.5f);

    float px0 = floor(u0 * hizW);
    float px1 = ceil (u1 * hizW);
    float py0 = floor(v0 * hizH);
    float py1 = ceil (v1 * hizH);

    float mip0 = max(0.0f, ceil(log2(max(px1 - px0, py1 - py0))) - 1.0f);
    float mip  = max(0.0f, mip0 - 1.0f);
    float sc   = exp2(-mip);

    int ix0 = int(floor(px0 * sc));
    int iy0 = int(floor(py0 * sc));
    int spanX = int(ceil(px1 * sc)) - ix0;
    int spanY = int(ceil(py1 * sc)) - iy0;

    if (spanX > 4 || spanY > 4)
    {
        mip = mip0;
        sc  = exp2(-mip);
        ix0 = int(floor(px0 * sc));
        iy0 = int(floor(py0 * sc));
        spanX = int(ceil(px1 * sc)) - ix0;
        spanY = int(ceil(py1 * sc)) - iy0;
    }

    if (spanX <= 0 || spanY <= 0)
        return false;

    float mipW = floor(hizW * sc);
    float mipH = floor(hizH * sc);
    float su = (float(ix0) + 0.5f) * rcp(mipW);
    float sv = (float(iy0) + 0.5f) * rcp(mipH);

    uint mipL = uint(round(max(mip, 0.0f)));
    uint texW, texH, numLevels;
    hizTex.GetDimensions(mipL, texW, texH, numLevels);

    int bx = int(floor(mad(su, float(texW), -0.5f)));
    int by = int(floor(mad(sv, float(texH), -0.5f)));
    int maxTx = int(texW) - 1;
    int maxTy = int(texH) - 1;

    int sx = min(spanX, 4);
    int sy = min(spanY, 4);
    for (int dy = 0; dy < sy; ++dy)
    {
        int y = clamp(by + dy, 0, maxTy);
        for (int dx = 0; dx < sx; ++dx)
        {
            int x = clamp(bx + dx, 0, maxTx);
            if (maxZ >= hizTex.Load(int3(x, y, mipL)).x)
                return true;
        }
    }
    return false;
}

[numthreads(64, 1, 1)]
void main(uint3 gid : SV_GroupID, uint3 gtid : SV_GroupThreadID)
{
    const uint t0 = (ud[1].x >> 5u) << 2u;
    const uint packedFlags = ud[1].z;

    const uint uavWord = table_word(t0, 20u);
    const uint uavShift = raw_shift_of(uavWord);
    RWByteAddressBuffer uavCounter = ResourceDescriptorHeap[min(uavWord, NULL_VIEW_SLOT)];

    const uint3 tabHead = t_tables.Load3(t0);
    uint batchBase;
    ByteAddressBuffer batchBuf = open_raw_word(tabHead.z, batchBase);

    const uint batchOff = (ud[1].y + gid.x + ud[2].y) << 4u;
    const uint4 batch = batchBuf.Load4(raw_off(batchBase, batchOff));
    const uint w0 = batch.x;
    const uint w1 = batch.y;
    const uint w2 = batch.z;
    const uint w3 = batch.w;

    const uint bucketIdx = ((w2 >> 24u) << 10u) | (w1 >> 22u);
    Buffer<float4> bucketBuf = ResourceDescriptorHeap[min(tabHead.x, NULL_VIEW_SLOT)];
    const int bucket = WaveReadLaneFirst(asint(bucketBuf.Load(bucketIdx).x));

    const uint counterOff = raw_off(uavShift, bucketIdx * (packedFlags & 0x03ffffffu));

    if (bucket == -1)
    {
        uint wCount = WaveActiveCountBits(true);
        if (WaveIsFirstLane())
        {
            uint dummy;
            uavCounter.InterlockedAdd(counterOff, wCount, dummy);
        }
        return;
    }

    const uint meshSlot = min(w0 & 0x1fffffu, VIEW_TITLE_LIMIT);
    const uint meshStride = t_strides.Load(meshSlot << 2u) & 0x3fffffffu;
    uint meshShift = 0u;
    uint meshHeader0;
    ByteAddressBuffer meshBuf = ResourceDescriptorHeap[meshSlot];
    if (meshStride != 0u)
    {
        meshShift = t_shifts.Load(meshSlot << 2u);
        meshHeader0 = meshBuf.Load(meshShift);
    }
    else
    {
        ConstantBuffer<HeaderCB> meshCB = ResourceDescriptorHeap[meshSlot];
        meshHeader0 = meshCB.d[0].x;
    }

    const uint meshletIdx = (w3 & 0xffffu) + gtid.x;
    if (meshletIdx >= (meshHeader0 & 0x1ffffu))
        return;

    const uint cullFlags = (w0 >> 21u) & 7u;
    bool visible = true;

    if (cullFlags != 0u)
    {
        const uint objSlot = min(w1 & 0x1fffffu, VIEW_TITLE_LIMIT);
        const uint matOff = (w2 & 0xffffffu) << (((w1 & 0x200000u) != 0u) ? 6u : 4u);
        float4 r0, r1, r2;
        if ((t_strides.Load(objSlot << 2u) & 0x3fffffffu) != 0u)
        {
            uint objShift = t_shifts.Load(objSlot << 2u);
            ByteAddressBuffer objBuf = ResourceDescriptorHeap[objSlot];
            r0 = asfloat(objBuf.Load4(matOff + objShift));
            r1 = asfloat(objBuf.Load4(matOff + 16u + objShift));
            r2 = asfloat(objBuf.Load4(matOff + 32u + objShift));
        }
        else
        {
            ConstantBuffer<MatCB> objCB = ResourceDescriptorHeap[objSlot];
            uint row = matOff >> 4u;
            r0 = objCB.rows[row];
            r1 = objCB.rows[row + 1u];
            r2 = objCB.rows[row + 2u];
        }

        if (meshStride == 0u)
            meshShift = t_shifts.Load(meshSlot << 2u);
        const uint mOff = (meshletIdx << 4u) + 12u;
        const uint4 mData = meshBuf.Load4(raw_off(meshShift, mOff));
        const uint m0 = mData.x;
        const uint b1 = mData.z;
        const uint b2 = mData.w;

        uint camBase;
        ByteAddressBuffer camCB = open_cbv_word(table_word(t0, 24u), camBase);
        const float4 cam208 = asfloat(camCB.Load4(camBase + 208u));
        const uint camSec = asuint(cam208.w);
        const float sx = float(int(camSec << 16u) >> 16);
        const float sy = float(int(camSec) >> 16);

        const float txSec = trunc(r0.w * 0.03125f);
        const float tySec = trunc(r1.w * 0.03125f);
        const float3 relOrig = float3(
            ((r0.w - cam208.x) - 32.0f * txSec) + 32.0f * (txSec - sx),
            ((r1.w - cam208.y) - 32.0f * tySec) + 32.0f * (tySec - sy),
            r2.w - cam208.z
        );

        const float scale = float(1u << (7u + (b1 >> 28u)));
        const float step  = scale * 0.0004884004884f;
        const float3 localC = float3(float(b1 & 4095u), float((b1 >> 12u) & 4095u), float(b2 & 4095u)) * step - scale;

        const float3 center = relOrig + r0.xyz * localC.x + r1.xyz * localC.y + r2.xyz * localC.z;
        const float maxScale = max(length(r0.xyz), max(length(r1.xyz), length(r2.xyz)));
        const float radius = maxScale * f16tof32(m0 >> 16u);

        if ((cullFlags & 1u) != 0u && (b2 >> 14u) != 0u)
        {
            float2 oct = float2(float((b2 >> 14u) & 63u), float((b2 >> 20u) & 63u)) * 0.0317460336f - 1.0f;
            float oz = 1.0f - abs(oct.x) - abs(oct.y);
            float t = saturate(-oz);
            oct.x += (oct.x >= 0.0f) ? -t : t;
            oct.y += (oct.y >= 0.0f) ? -t : t;
            float3 coneAxis = normalize(float3(oct.x, oct.y, oz));
            float coneCutoff = float(b2 >> 26u) * 0.0317460336f - 1.0f;

            float3 worldAxis = normalize(r0.xyz * coneAxis.x + r1.xyz * coneAxis.y + r2.xyz * coneAxis.z);
            const bool isOrtho = (((w0 >> 21u) | (packedFlags >> 23u)) & 8u) != 0u;
            if (isOrtho)
            {
                float3 viewDir = asfloat(camCB.Load3(camBase + 160u));
                visible = (dot(viewDir, worldAxis) > coneCutoff);
            }
            else
            {
                visible = (dot(center, worldAxis) < mad(coneCutoff, -length(center), radius));
            }
        }

        if (visible && (cullFlags & 2u) != 0u)
        {
            visible = test_frustum(camCB, camBase, center, radius);
        }

        if (visible && (cullFlags & 4u) != 0u)
        {
            uint screenBase;
            ByteAddressBuffer screenBuf = open_raw_word(tabHead.y, screenBase);
            Texture2D<float4> hizTex = ResourceDescriptorHeap[min(table_word(t0, 12u), NULL_VIEW_SLOT)];
            visible = test_hiz(camCB, camBase, screenBuf, screenBase, hizTex, center, radius);
        }
    }

    if (visible)
    {
        uint activeCount = WaveActiveCountBits(true);
        uint laneOff     = WavePrefixCountBits(true);
        uint baseSlot    = 0u;
        if (WaveIsFirstLane())
            uavCounter.InterlockedAdd(counterOff, activeCount, baseSlot);

        const uint outBase = (uint(bucket) << 4u) & 0x7fff0u;
        const uint outIdx  = min(outBase + WaveReadLaneFirst(baseSlot) + laneOff, 134217727u);
        const uint outWord = (w3 & 0xffff0000u) | meshletIdx;

        RWBuffer<float4> outBuf = ResourceDescriptorHeap[min(table_word(t0, 16u), NULL_VIEW_SLOT)];
        float fv = asfloat(outWord);
        outBuf[outIdx] = float4(fv, fv, fv, fv);
    }
}
