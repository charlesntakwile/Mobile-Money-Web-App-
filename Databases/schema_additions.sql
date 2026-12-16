-- Run this ONCE in momodb (after Project 10's tables and procedures exist).
-- It adds safe views, a login procedure with lockout, an unblock procedure,
-- and a limited database user for the web app (never use root in an app).
USE momodb;






CREATE USER IF NOT EXISTS 'momo_app'@'localhost' IDENTIFIED BY 'MomoApp#2026';
GRANT SELECT ON momodb.v_wallets TO 'momo_app'@'localhost';
GRANT SELECT ON momodb.v_txn_detail TO 'momo_app'@'localhost';
GRANT EXECUTE ON PROCEDURE momodb.sp_login TO 'momo_app'@'localhost';
GRANT EXECUTE ON PROCEDURE momodb.sp_send TO 'momo_app'@'localhost';
GRANT EXECUTE ON PROCEDURE momodb.sp_cash_in TO 'momo_app'@'localhost';
GRANT EXECUTE ON PROCEDURE momodb.sp_unblock TO 'momo_app'@'localhost';

