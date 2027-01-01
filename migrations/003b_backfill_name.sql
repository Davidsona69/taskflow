-- Release 2 of 3: while release 1 was rolling out, copies of the version before it still wrote rows without a name.
UPDATE tasks SET name = title WHERE name IS NULL;
