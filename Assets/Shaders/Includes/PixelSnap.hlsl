#ifndef PIXEL_SNAP_INCLUDED
#define PIXEL_SNAP_INCLUDED

void PixelSnap_float(float3 PositionOS, float PixelResolution, out float3 SnappedPositionOS)
{
    float3 positionWS = TransformObjectToWorld(PositionOS);
    float3 positionVS = TransformWorldToView(positionWS);

    float pixelSize = 1.0 / PixelResolution;

    positionVS.xy = floor(positionVS.xy / pixelSize) * pixelSize;

    float3 snappedWS = TransformViewToWorld(positionVS);
    SnappedPositionOS = TransformWorldToObject(snappedWS);
}

#endif