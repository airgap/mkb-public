USE NS mkb DB mkb;

-- Example topology — replace with your own hosts/services.
-- Tailscale tailnet IPs are in the 100.64.0.0/10 (CGNAT) range.
CREATE host:desktop SET name='desktop', kind='workstation', os='Linux',
  addresses=['100.64.0.10'], notes='main workstation';
CREATE host:laptop  SET name='laptop',  kind='laptop',   os='Linux',   addresses=['100.64.0.11'];
CREATE host:phone   SET name='phone',   kind='phone',    os='Android', addresses=['100.64.0.12'];
CREATE host:db      SET name='db',      kind='vps',      os='Linux',   addresses=['100.64.0.2'],
  notes='cloud host running the knowledge base';

-- Tailscale mesh: model the hub-and-spoke you care about
RELATE host:desktop->connects_to->host:laptop SET via='tailscale', protocol='wireguard';
RELATE host:desktop->connects_to->host:phone  SET via='tailscale', protocol='wireguard';
RELATE host:desktop->connects_to->host:db     SET via='tailscale', protocol='wireguard';

-- The DB host runs SurrealDB
CREATE service:surrealdb SET name='surrealdb', port=8000, protocol='ws';
RELATE host:db->runs->service:surrealdb;

-- Example knowledge: a project, a concept, and a note linking them
CREATE project:example SET name='Example Project', slug='example', status='active',
  summary='A sample project — replace with your own.', tech=['rust','sqlite'];
CREATE concept:tailscale SET name='tailscale', kind='tool',
  description='WireGuard-based mesh VPN with MagicDNS.';
CREATE note:welcome SET title='Welcome to MKB',
  body='Example note. Create projects, notes, concepts, hosts and services, and link them — the value is in the links.',
  project=project:example, concepts=[concept:tailscale], tags=['getting-started'];
