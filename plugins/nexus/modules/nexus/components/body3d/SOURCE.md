# 3D Body Turntable Assets

- **Asset Source:** Blender Studio Human Base Meshes v1.4.1 (`GEO-body_male_realistic`, `GEO-body_female_realistic` + eye meshes)
- **License:** CC0 1.0 Public Domain (`README Important Info` inside `human_base_meshes_bundle.blend`)
- **Download URL:** <https://download.blender.org/demo/asset-bundles/human-base-meshes/human-base-meshes-bundle-v1.4.1.zip>
- **Renderer:** Blender 4.5.17 LTS (`Cycles CPU`, 16 samples, OpenImageDenoise, transparent film, `Standard` view transform, `0.62` gray matte clay roughness `0.55` with crevice AO, 3-point soft area lighting, ortho `360x720`, `60` frames x `6°`)
- **Regeneration Command:**
  ```bash
  /home/llocphann/.local/share/alis/wallfx-venv/venv/bin/python scripts/build-body3d-frames.py \
    --bundle /home/llocphann/.cache/alis/tools/human-base-meshes/human-base-meshes-bundle-v1.4.1/human_base_meshes_bundle.blend --frames 60 --samples 16
  ```
