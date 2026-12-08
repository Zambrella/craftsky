-- Repository repair merges the signed repository's bytewise key order with
-- AppView source rows. Keep its keyset pages indexed in every database locale.
CREATE INDEX tap_source_records_repair_order_idx
    ON tap_source_records (did, uri COLLATE "C");
