import json

from scripts import who_has


def test_it_finds_the_old_version_and_where_it_runs(tmp_path, monkeypatch, capsys):
    old, new = "a" * 64, "b" * 64
    (tmp_path / "apps").mkdir()
    (tmp_path / "apps" / "taskflow-prod.yaml").write_text(
        f"image: {{ digest: sha256:{old} }}\n"
    )
    monkeypatch.setattr(who_has, "CONFIG", tmp_path)
    for digest, version in ((old, "1.9.0"), (new, "1.10.0")):
        (tmp_path / f"{digest}.json").write_text(
            json.dumps({"components": [{"name": "starlette", "version": version}]})
        )
    files = [str(tmp_path / f"{d}.json") for d in (old, new)]
    assert who_has.main("starlette", "1.10.0", files) == 1
    lines = capsys.readouterr().out.splitlines()
    assert "1.9.0  AFFECTED  runs in: prod" in lines[0]
    assert "1.10.0  not affected  runs in: nowhere" in lines[1]
