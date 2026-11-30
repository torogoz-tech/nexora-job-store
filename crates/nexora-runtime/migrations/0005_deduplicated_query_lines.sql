LOCK TABLE nexora_runtime.query_lines IN SHARE MODE;

CREATE TABLE nexora_runtime.query_line_contents(
 tenant_id text NOT NULL,
 content_key text NOT NULL,
 content bytea NOT NULL,
 search_text text NOT NULL,
 PRIMARY KEY(tenant_id,content_key)
);

INSERT INTO nexora_runtime.query_line_contents(tenant_id,content_key,content,search_text)
SELECT DISTINCT ON (tenant_id,encode(sha256(content),'hex'))
 tenant_id,encode(sha256(content),'hex'),content,search_text
FROM nexora_runtime.query_lines
ORDER BY tenant_id,encode(sha256(content),'hex');

DO $$
BEGIN
 IF EXISTS(
  SELECT 1
  FROM nexora_runtime.query_lines AS source
  JOIN nexora_runtime.query_line_contents AS content
   ON content.tenant_id=source.tenant_id
   AND content.content_key=encode(sha256(source.content),'hex')
  WHERE content.content<>source.content
 ) THEN
  RAISE EXCEPTION 'SHA-256 collision while deduplicating query lines';
 END IF;
END $$;

CREATE TABLE nexora_runtime.query_lines_v5(
 tenant_id text NOT NULL,
 repository_id text NOT NULL,
 snapshot_id text NOT NULL,
 path text COLLATE "C" NOT NULL,
 line_number integer NOT NULL,
 content_key text NOT NULL,
 line_checksum text NOT NULL,
 PRIMARY KEY(tenant_id,repository_id,snapshot_id,path,line_number),
 FOREIGN KEY(tenant_id,repository_id,snapshot_id,path)
  REFERENCES nexora_runtime.query_files(tenant_id,repository_id,snapshot_id,path),
 FOREIGN KEY(tenant_id,content_key)
  REFERENCES nexora_runtime.query_line_contents(tenant_id,content_key)
);

INSERT INTO nexora_runtime.query_lines_v5(
 tenant_id,repository_id,snapshot_id,path,line_number,content_key,line_checksum
)
SELECT tenant_id,repository_id,snapshot_id,path,line_number,
 encode(sha256(content),'hex'),content_hash
FROM nexora_runtime.query_lines;

DROP TABLE nexora_runtime.query_lines;
ALTER TABLE nexora_runtime.query_lines_v5 RENAME TO query_lines;
CREATE INDEX query_line_contents_trigram
 ON nexora_runtime.query_line_contents USING gin(search_text gin_trgm_ops);

DELETE FROM nexora_runtime.schema_versions;
INSERT INTO nexora_runtime.schema_versions VALUES(5);
