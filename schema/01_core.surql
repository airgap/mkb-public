USE NS mkb DB mkb;

-- ── project ───────────────────────────────────────────────
DEFINE TABLE project SCHEMAFULL;
DEFINE FIELD name    ON project TYPE string;
DEFINE FIELD slug    ON project TYPE string;
DEFINE FIELD status  ON project TYPE string
  ASSERT $value IN ['active','paused','archived','idea'] DEFAULT 'active';
DEFINE FIELD summary ON project TYPE option<string>;
DEFINE FIELD tech    ON project TYPE option<array<string>>;
DEFINE FIELD created ON project TYPE datetime DEFAULT time::now();
DEFINE FIELD updated ON project TYPE datetime VALUE time::now();
DEFINE INDEX project_slug ON project FIELDS slug UNIQUE;

-- ── concept (reusable tech / pattern / protocol / idea) ────
DEFINE TABLE concept SCHEMAFULL;
DEFINE FIELD name        ON concept TYPE string;
DEFINE FIELD kind        ON concept TYPE string
  ASSERT $value IN ['tech','pattern','protocol','idea','tool'] DEFAULT 'tech';
DEFINE FIELD description ON concept TYPE option<string>;
DEFINE INDEX concept_name ON concept FIELDS name UNIQUE;

-- ── note (the main payload) ────────────────────────────────
DEFINE TABLE note SCHEMAFULL;
DEFINE FIELD title    ON note TYPE string;
DEFINE FIELD body     ON note TYPE string;                      -- markdown
DEFINE FIELD project  ON note TYPE option<record<project>>;
DEFINE FIELD concepts ON note TYPE option<array<record<concept>>> DEFAULT [];
DEFINE FIELD tags     ON note TYPE option<array<string>> DEFAULT [];
DEFINE FIELD source   ON note TYPE option<string>;             -- url / file / chat ref
DEFINE FIELD embedding ON note TYPE option<array<float>>;      -- filled by embed step
DEFINE FIELD created  ON note TYPE datetime DEFAULT time::now();
DEFINE FIELD updated  ON note TYPE datetime VALUE time::now();
DEFINE INDEX note_title ON note FIELDS title;
