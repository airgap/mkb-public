USE NS mkb DB mkb;

-- ── host (topology node) ───────────────────────────────────
DEFINE TABLE host SCHEMAFULL;
DEFINE FIELD name      ON host TYPE string;
DEFINE FIELD kind      ON host TYPE string
  ASSERT $value IN ['workstation','laptop','handheld','phone','router','vps','container','nas'];
DEFINE FIELD addresses ON host TYPE option<array<string>> DEFAULT []; -- LAN/tailnet IPs
DEFINE FIELD os        ON host TYPE option<string>;
DEFINE FIELD project   ON host TYPE option<record<project>>;        -- if topology is project-scoped
DEFINE FIELD notes     ON host TYPE option<string>;
DEFINE INDEX host_name ON host FIELDS name UNIQUE;

-- ── service ────────────────────────────────────────────────
DEFINE TABLE service SCHEMAFULL;
DEFINE FIELD name     ON service TYPE string;
DEFINE FIELD port     ON service TYPE option<int>;
DEFINE FIELD protocol ON service TYPE option<string>;

-- ── edges ──────────────────────────────────────────────────
DEFINE TABLE connects_to TYPE RELATION FROM host TO host SCHEMAFULL;
DEFINE FIELD via      ON connects_to TYPE option<string>;  -- tailscale | lan | wireguard | usb
DEFINE FIELD protocol ON connects_to TYPE option<string>;
DEFINE FIELD port     ON connects_to TYPE option<int>;
DEFINE FIELD iface    ON connects_to TYPE option<string>;

DEFINE TABLE runs       TYPE RELATION FROM host TO service SCHEMAFULL;
DEFINE TABLE depends_on TYPE RELATION FROM service TO service SCHEMAFULL;
DEFINE FIELD note ON depends_on TYPE option<string>;

DEFINE TABLE references  TYPE RELATION SCHEMAFULL;  -- note -> any
DEFINE FIELD note ON references TYPE option<string>;
DEFINE TABLE relates_to  TYPE RELATION FROM note TO note SCHEMAFULL;
DEFINE FIELD kind ON relates_to TYPE option<string>;
