using UnityEngine;
using System.Collections.Generic;

[ExecuteAlways]
[DisallowMultipleComponent]
public class BillboardInstancer : MonoBehaviour
{
    [Header("Instancing")]
    [SerializeField] private Mesh _quadMesh;
    [SerializeField] private Material _material;
    [SerializeField] private int _instanceCount = 1000;
    [SerializeField] private Vector2 _areaSize = new Vector2(100, 100);
    [SerializeField] private float _height = 0f;
    [SerializeField] private Vector2 _scaleRange = new Vector2(0.8f, 1.2f);

    private List<Matrix4x4> _matrices = new List<Matrix4x4>();

    private void OnEnable()
    {
        RebuildMatrices();
    }

    private void OnValidate()
    {
        RebuildMatrices();
    }

    private void RebuildMatrices()
    {
        _matrices.Clear();
        for (int i = 0; i < _instanceCount; i++)
        {
            float x = Random.Range(-_areaSize.x * 0.5f, _areaSize.x * 0.5f);
            float z = Random.Range(-_areaSize.y * 0.5f, _areaSize.y * 0.5f);
            float s = Random.Range(_scaleRange.x, _scaleRange.y);
            Vector3 pos = transform.position + new Vector3(x, _height, z);
            Quaternion rot = Quaternion.Euler(0f, Random.Range(0f, 360f), 0f);
            Matrix4x4 m = Matrix4x4.TRS(pos, rot, Vector3.one * s);
            _matrices.Add(m);
        }
    }

    private void Update()
    {
        if (_quadMesh == null || _material == null) return;

        //Graphics.DrawMeshInstanced(_quadMesh, 0, _material, _matrices);


        // draw in batches of 1023 (Unity limit)
        //int batchSize = 2000;
        for (int i = 0; i < _matrices.Count; i += 1)
        {
            var renderParams = new RenderParams(_material);
            Graphics.DrawMesh(_quadMesh, _matrices[i], _material, 0);
        }
    }
}
