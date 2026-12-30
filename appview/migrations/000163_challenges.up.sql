CREATE TABLE craftsky_challenges (
 slug text PRIMARY KEY,
 hashtag text NOT NULL,
 name text NOT NULL,
 short_name text NOT NULL,
 starts_at timestamptz NOT NULL,
 ends_at timestamptz NOT NULL,
 published boolean NOT NULL DEFAULT false,
 display_priority integer NOT NULL DEFAULT 0,
 crafts text[] NOT NULL DEFAULT '{}',
 description text NOT NULL DEFAULT '',
 rules text NOT NULL DEFAULT '',
 prizes text NOT NULL DEFAULT '',
 terms text NOT NULL DEFAULT '',
 max_entries_per_person integer,
 icon_svg text,
 cover_image_url text
);

ALTER TABLE craftsky_challenges
 ADD COLUMN identity_locked boolean NOT NULL DEFAULT false,
 ADD CHECK (slug COLLATE "C" ~ '^[a-z0-9]+(-[a-z0-9]+)*$' AND length(slug)<=100),
 ADD CHECK (hashtag COLLATE "C" ~ '^[A-Za-z0-9_]{1,128}$' AND hashtag ~ '[A-Za-z]'),
 ADD CHECK (name ~ '[^[:space:]]' AND short_name ~ '[^[:space:]]' AND length(name)<=200 AND length(short_name)<=60),
 ADD CHECK (isfinite(starts_at) AND isfinite(ends_at) AND starts_at<ends_at),
 ADD CHECK (starts_at >= timestamptz '0001-01-01 00:00:00+00'
            AND ends_at < timestamptz '10000-01-01 00:00:00+00'),
 ADD CHECK (max_entries_per_person>0),
 ADD CHECK (crafts <@ ARRAY['knitting','crochet','sewing','embroidery','quilting','cross-stitch','spinning','dyeing','punch-needle','macrame','weaving','felting']),
 ADD CHECK (octet_length(description)+octet_length(prizes)+octet_length(terms)+octet_length(rules)<=32768);
CREATE UNIQUE INDEX challenge_tag ON craftsky_challenges(lower(hashtag COLLATE "C"));

CREATE FUNCTION lock_challenge_identity() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    protected boolean := false;
    observed_at timestamptz := clock_timestamp();
BEGIN
    -- A scheduled launch can pass without a visitor or a write.
    IF TG_OP <> 'INSERT' THEN
        protected := OLD.identity_locked OR (OLD.published AND OLD.starts_at <= observed_at);
        IF protected AND (TG_OP='DELETE' OR OLD.slug IS DISTINCT FROM NEW.slug OR
            lower(OLD.hashtag COLLATE "C") IS DISTINCT FROM lower(NEW.hashtag COLLATE "C")) THEN
            RAISE EXCEPTION 'Public challenge identity is permanent';
        END IF;
    END IF;
    IF TG_OP='DELETE' THEN RETURN OLD; END IF;
    IF array_ndims(NEW.crafts) > 1 OR cardinality(NEW.crafts) <>
       (SELECT count(DISTINCT craft) FROM unnest(NEW.crafts) AS craft) THEN
        RAISE EXCEPTION 'Expected a flat list of distinct challenge crafts';
    END IF;
    NEW.identity_locked := protected OR (NEW.published AND NEW.starts_at <= observed_at);
    RETURN NEW;
END;
$$;
CREATE TRIGGER challenge_identity BEFORE INSERT OR UPDATE OR DELETE ON craftsky_challenges
FOR EACH ROW EXECUTE FUNCTION lock_challenge_identity();

-- Readers can still see the old scheduled version while an edit is open.
-- Recheck at commit in case it launched between the write and commit.
CREATE FUNCTION check_challenge_launch() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF OLD.published AND NOT OLD.identity_locked AND OLD.starts_at <= clock_timestamp()
       AND NOT EXISTS (
           SELECT 1 FROM craftsky_challenges
           WHERE slug = OLD.slug
             AND lower(hashtag COLLATE "C") = lower(OLD.hashtag COLLATE "C")
             AND (identity_locked OR (published AND starts_at <= clock_timestamp()))
       ) THEN
        RAISE EXCEPTION 'Challenge launched during edit. Retry the transaction';
    END IF;
    RETURN NULL;
END;
$$;
CREATE CONSTRAINT TRIGGER challenge_launch AFTER UPDATE OR DELETE ON craftsky_challenges
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_challenge_launch();
