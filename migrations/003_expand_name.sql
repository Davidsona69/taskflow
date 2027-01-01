-- Release 1 of 3 in renaming "title" to "name": add the new column next to the old one.
ALTER TABLE tasks ADD COLUMN IF NOT EXISTS name TEXT;

-- Release 3 no longer fills in the title. Without this step, its first INSERT would be refused.
ALTER TABLE tasks ALTER COLUMN title DROP NOT NULL;

-- Copy the old values in small portions. One big UPDATE would lock every row until the last one is done.
DO $$
DECLARE
    portion CONSTANT integer := 5000;
    first_id integer := 0;
    last_id integer;
BEGIN
    SELECT coalesce(max(id), 0) INTO last_id FROM tasks;
    WHILE first_id <= last_id LOOP
        UPDATE tasks SET name = title
        WHERE id >= first_id AND id < first_id + portion AND name IS NULL;
        COMMIT;
        PERFORM pg_sleep(0.02);
        first_id := first_id + portion;
    END LOOP;
END $$;
