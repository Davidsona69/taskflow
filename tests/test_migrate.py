"""How migration files are read. Running them needs a database, see test_integration.py."""

from src import migrate


def test_an_empty_line_separates_the_steps():
    sql = "-- why\nALTER TABLE a ADD b TEXT;\n\n-- only a comment\n\nDROP TABLE c;\n"
    assert migrate.steps(sql) == ["ALTER TABLE a ADD b TEXT;", "DROP TABLE c;"]


def test_every_file_has_at_least_one_step():
    files = list(migrate.MIGRATIONS.glob("*.sql"))
    assert files
    for file in files:
        assert migrate.steps(file.read_text(encoding="utf-8")), file.name
