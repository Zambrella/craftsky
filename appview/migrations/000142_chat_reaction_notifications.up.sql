ALTER TABLE chat_notifications DROP CONSTRAINT chat_notifications_kind_check;
ALTER TABLE chat_notifications ADD CONSTRAINT chat_notifications_kind_check
    CHECK (kind IN ('normal', 'request', 'catchUp', 'reaction'));
