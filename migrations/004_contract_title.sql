-- Release 3 of 3, after every copy has stopped using "title". There is no way back from here.
-- This comes first on purpose: if any row still has no name, it fails, and the title is not dropped.
ALTER TABLE tasks ALTER COLUMN name SET NOT NULL;

ALTER TABLE tasks DROP COLUMN IF EXISTS title;
