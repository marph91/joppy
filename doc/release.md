# Release workflow

1. increment version (in `pyproject.toml`)
2. commit and push
3. `git tag vx.y.z`
4. `git push origin vx.y.z`
5. Release will be uploaded to pypi by "build" workflow
