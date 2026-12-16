-- phpMyAdmin SQL Dump
-- version 5.2.1
-- https://www.phpmyadmin.net/
--
-- Host: 127.0.0.1:3306
-- Generation Time: Dec 15, 2026 at 08:17 PM
-- Server version: 9.1.0
-- PHP Version: 8.3.14

SET SQL_MODE = "NO_AUTO_VALUE_ON_ZERO";
START TRANSACTION;
SET time_zone = "+00:00";


/*!40101 SET @OLD_CHARACTER_SET_CLIENT=@@CHARACTER_SET_CLIENT */;
/*!40101 SET @OLD_CHARACTER_SET_RESULTS=@@CHARACTER_SET_RESULTS */;
/*!40101 SET @OLD_COLLATION_CONNECTION=@@COLLATION_CONNECTION */;
/*!40101 SET NAMES utf8mb4 */;

--
-- Database: `momodb`
--

DELIMITER $$
--
-- Procedures
--
DROP PROCEDURE IF EXISTS `sp_cash_in`$$
CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_cash_in` (IN `p_agent` VARCHAR(15), IN `p_customer` VARCHAR(15), IN `p_amount` DECIMAL(15,2))   BEGIN
  DECLARE v_a INT;
  DECLARE v_c INT;
  DECLARE v_bal DECIMAL(15,2);
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;
  IF p_amount <= 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Amount must be positive';
  END IF;
  START TRANSACTION;
  SELECT wallet_id, balance INTO v_a, v_bal FROM wallets
  WHERE phone = p_agent AND wallet_type = 'AGENT' AND status = 'ACTIVE'
  FOR UPDATE;
  SELECT wallet_id INTO v_c FROM wallets
  WHERE phone = p_customer AND status = 'ACTIVE' FOR UPDATE;
  IF v_a IS NULL OR v_c IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Wallet not found or blocked';
  END IF;
  IF v_bal < p_amount THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Agent float too low';
  END IF;
  UPDATE wallets SET balance = balance - p_amount WHERE wallet_id = v_a;
  UPDATE wallets SET balance = balance + p_amount WHERE wallet_id = v_c;
  INSERT INTO transactions (ref, txn_type, from_wallet, to_wallet, amount, fee)
  VALUES (CONCAT('MM', UUID_SHORT()), 'CASH_IN', v_a, v_c, p_amount, 0);
  COMMIT;
END$$

DROP PROCEDURE IF EXISTS `sp_login`$$
CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_login` (IN `p_phone` VARCHAR(15), IN `p_pin` VARCHAR(10))   BEGIN
  DECLARE v_id INT;
  DECLARE v_status VARCHAR(10);
  DECLARE v_pin CHAR(64);
  SELECT wallet_id, status, pin_hash INTO v_id, v_status, v_pin
  FROM wallets WHERE phone = p_phone;
  IF v_id IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid phone number or PIN';
  END IF;
  IF v_status <> 'ACTIVE' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Wallet is blocked. Visit an agent.';
  END IF;
  IF v_pin <> SHA2(p_pin, 256) THEN
    UPDATE wallets SET failed_attempts = failed_attempts + 1 WHERE wallet_id = v_id;
    UPDATE wallets SET status = 'BLOCKED'
    WHERE wallet_id = v_id AND failed_attempts >= 3;
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid phone number or PIN';
  END IF;
  UPDATE wallets SET failed_attempts = 0 WHERE wallet_id = v_id;
  SELECT wallet_id, owner_name, wallet_type, phone FROM wallets WHERE wallet_id = v_id;
END$$

DROP PROCEDURE IF EXISTS `sp_send`$$
CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_send` (IN `p_from` VARCHAR(15), IN `p_to` VARCHAR(15), IN `p_amount` DECIMAL(15,2), IN `p_pin` VARCHAR(10))   BEGIN
  DECLARE v_from INT;
  DECLARE v_to INT;
  DECLARE v_bal DECIMAL(15,2);
  DECLARE v_status VARCHAR(10);
  DECLARE v_pin CHAR(64);
  DECLARE v_fee DECIMAL(10,2) DEFAULT 0;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;
  IF p_amount <= 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Amount must be positive';
  END IF;
  SELECT wallet_id, status, pin_hash INTO v_from, v_status, v_pin
  FROM wallets WHERE phone = p_from;
  IF v_from IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Sender not found';
  END IF;  IF v_status <> 'ACTIVE' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Wallet is blocked';
  END IF;
  IF v_pin <> SHA2(p_pin, 256) THEN
    UPDATE wallets SET failed_attempts = failed_attempts + 1
    WHERE wallet_id = v_from;
    UPDATE wallets SET status = 'BLOCKED'
    WHERE wallet_id = v_from AND failed_attempts >= 3;
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Wrong PIN';
  END IF;
  UPDATE wallets SET failed_attempts = 0 WHERE wallet_id = v_from;
  SELECT wallet_id INTO v_to FROM wallets
  WHERE phone = p_to AND status = 'ACTIVE';
  IF v_to IS NULL OR v_to = v_from THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid receiver';
  END IF;
  SELECT fee INTO v_fee FROM fee_tiers
  WHERE p_amount BETWEEN min_amt AND max_amt LIMIT 1;
  START TRANSACTION;
  SELECT balance INTO v_bal FROM wallets WHERE wallet_id = v_from FOR UPDATE;
  IF v_bal < p_amount + v_fee THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Insufficient balance';
  END IF;
  UPDATE wallets SET balance = balance - (p_amount + v_fee)
  WHERE wallet_id = v_from;
  UPDATE wallets SET balance = balance + p_amount WHERE wallet_id = v_to;
  UPDATE wallets SET balance = balance + v_fee WHERE phone = '0000000000';
  INSERT INTO transactions (ref, txn_type, from_wallet, to_wallet, amount, fee)
  VALUES (CONCAT('MM', UUID_SHORT()), 'SEND', v_from, v_to, p_amount, v_fee);
  COMMIT;
END$$

DROP PROCEDURE IF EXISTS `sp_unblock`$$
CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_unblock` (IN `p_phone` VARCHAR(15))   BEGIN
  UPDATE wallets SET status = 'ACTIVE', failed_attempts = 0 WHERE phone = p_phone;
END$$

DELIMITER ;

-- --------------------------------------------------------

--
-- Table structure for table `fee_tiers`
--

DROP TABLE IF EXISTS `fee_tiers`;
CREATE TABLE IF NOT EXISTS `fee_tiers` (
  `tier_id` int NOT NULL AUTO_INCREMENT,
  `min_amt` decimal(15,2) NOT NULL,
  `max_amt` decimal(15,2) NOT NULL,
  `fee` decimal(10,2) NOT NULL,
  PRIMARY KEY (`tier_id`)
) ENGINE=MyISAM AUTO_INCREMENT=5 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

--
-- Dumping data for table `fee_tiers`
--

INSERT INTO `fee_tiers` (`tier_id`, `min_amt`, `max_amt`, `fee`) VALUES
(1, 0.00, 10000.00, 100.00),
(2, 10000.01, 100000.00, 300.00),
(3, 100000.01, 500000.00, 800.00),
(4, 500000.01, 2000000.00, 1500.00);

-- --------------------------------------------------------

--
-- Table structure for table `transactions`
--

DROP TABLE IF EXISTS `transactions`;
CREATE TABLE IF NOT EXISTS `transactions` (
  `txn_id` bigint NOT NULL AUTO_INCREMENT,
  `ref` varchar(30) NOT NULL,
  `txn_type` enum('CASH_IN','CASH_OUT','SEND','PAYMENT') NOT NULL,
  `from_wallet` int NOT NULL,
  `to_wallet` int NOT NULL,
  `amount` decimal(15,2) NOT NULL,
  `fee` decimal(10,2) NOT NULL DEFAULT '0.00',
  `status` enum('SUCCESS','FAILED') NOT NULL DEFAULT 'SUCCESS',
  `created_at` timestamp NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`txn_id`),
  UNIQUE KEY `ref` (`ref`),
  KEY `from_wallet` (`from_wallet`),
  KEY `to_wallet` (`to_wallet`)
) ENGINE=MyISAM AUTO_INCREMENT=3 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

--
-- Dumping data for table `transactions`
--

INSERT INTO `transactions` (`txn_id`, `ref`, `txn_type`, `from_wallet`, `to_wallet`, `amount`, `fee`, `status`, `created_at`) VALUES
(1, 'MM102193951863209984', 'CASH_IN', 2, 3, 30000.00, 0.00, 'SUCCESS', '2026-12-03 04:34:02'),
(2, 'MM102193951863209985', 'SEND', 3, 4, 15000.00, 300.00, 'SUCCESS', '2026-12-03 04:34:02');

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_txn_detail`
-- (See below for the actual view)
--
DROP VIEW IF EXISTS `v_txn_detail`;
CREATE TABLE IF NOT EXISTS `v_txn_detail` (
`txn_id` bigint
,`ref` varchar(30)
,`txn_type` enum('CASH_IN','CASH_OUT','SEND','PAYMENT')
,`amount` decimal(15,2)
,`fee` decimal(10,2)
,`status` enum('SUCCESS','FAILED')
,`created_at` timestamp
,`from_phone` varchar(15)
,`from_name` varchar(100)
,`to_phone` varchar(15)
,`to_name` varchar(100)
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_wallets`
-- (See below for the actual view)
--
DROP VIEW IF EXISTS `v_wallets`;
CREATE TABLE IF NOT EXISTS `v_wallets` (
`wallet_id` int
,`phone` varchar(15)
,`owner_name` varchar(100)
,`wallet_type` enum('CUSTOMER','AGENT','MERCHANT','COMPANY')
,`balance` decimal(15,2)
,`status` enum('ACTIVE','BLOCKED')
,`failed_attempts` tinyint
);

-- --------------------------------------------------------

--
-- Table structure for table `wallets`
--

DROP TABLE IF EXISTS `wallets`;
CREATE TABLE IF NOT EXISTS `wallets` (
  `wallet_id` int NOT NULL AUTO_INCREMENT,
  `phone` varchar(15) NOT NULL,
  `owner_name` varchar(100) NOT NULL,
  `wallet_type` enum('CUSTOMER','AGENT','MERCHANT','COMPANY') NOT NULL,
  `balance` decimal(15,2) NOT NULL DEFAULT '0.00',
  `pin_hash` char(64) NOT NULL,
  `status` enum('ACTIVE','BLOCKED') NOT NULL DEFAULT 'ACTIVE',
  `failed_attempts` tinyint NOT NULL DEFAULT '0',
  `created_at` timestamp NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`wallet_id`),
  UNIQUE KEY `phone` (`phone`)
) ENGINE=MyISAM AUTO_INCREMENT=6 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

--
-- Dumping data for table `wallets`
--

INSERT INTO `wallets` (`wallet_id`, `phone`, `owner_name`, `wallet_type`, `balance`, `pin_hash`, `status`, `failed_attempts`, `created_at`) VALUES
(1, '0000000000', 'Company Revenue', 'COMPANY', 300.00, '888df25ae35772424a560c7152a1de794440e0ea5cfee62828333a456a506e05', 'ACTIVE', 0, '2026-12-03 04:30:42'),
(2, '0999000001', 'Agent Lilongwe 01', 'AGENT', 4970000.00, '03ac674216f3e15c761ee1a5e255f067953623c8b388b4459e13f978d7c846f4', 'ACTIVE', 0, '2026-12-03 04:30:42'),
(3, '0888111111', 'Tadala Chirwa', 'CUSTOMER', 34700.00, '03ac674216f3e15c761ee1a5e255f067953623c8b388b4459e13f978d7c846f4', 'BLOCKED', 3, '2026-12-03 04:30:42'),
(4, '0888222222', 'Madalitso Kumwenda', 'CUSTOMER', 65000.00, '03ac674216f3e15c761ee1a5e255f067953623c8b388b4459e13f978d7c846f4', 'ACTIVE', 0, '2026-12-03 04:30:42'),
(5, '0999555555', 'City Supermarket', 'MERCHANT', 0.00, '03ac674216f3e15c761ee1a5e255f067953623c8b388b4459e13f978d7c846f4', 'ACTIVE', 0, '2026-12-03 04:30:42');

-- --------------------------------------------------------

--
-- Structure for view `v_txn_detail`
--
DROP TABLE IF EXISTS `v_txn_detail`;

DROP VIEW IF EXISTS `v_txn_detail`;
CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `v_txn_detail`  AS SELECT `t`.`txn_id` AS `txn_id`, `t`.`ref` AS `ref`, `t`.`txn_type` AS `txn_type`, `t`.`amount` AS `amount`, `t`.`fee` AS `fee`, `t`.`status` AS `status`, `t`.`created_at` AS `created_at`, `fw`.`phone` AS `from_phone`, `fw`.`owner_name` AS `from_name`, `tw`.`phone` AS `to_phone`, `tw`.`owner_name` AS `to_name` FROM ((`transactions` `t` join `wallets` `fw` on((`t`.`from_wallet` = `fw`.`wallet_id`))) join `wallets` `tw` on((`t`.`to_wallet` = `tw`.`wallet_id`))) ;

-- --------------------------------------------------------

--
-- Structure for view `v_wallets`
--
DROP TABLE IF EXISTS `v_wallets`;

DROP VIEW IF EXISTS `v_wallets`;
CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `v_wallets`  AS SELECT `wallets`.`wallet_id` AS `wallet_id`, `wallets`.`phone` AS `phone`, `wallets`.`owner_name` AS `owner_name`, `wallets`.`wallet_type` AS `wallet_type`, `wallets`.`balance` AS `balance`, `wallets`.`status` AS `status`, `wallets`.`failed_attempts` AS `failed_attempts` FROM `wallets` ;
COMMIT;

/*!40101 SET CHARACTER_SET_CLIENT=@OLD_CHARACTER_SET_CLIENT */;
/*!40101 SET CHARACTER_SET_RESULTS=@OLD_CHARACTER_SET_RESULTS */;
/*!40101 SET COLLATION_CONNECTION=@OLD_COLLATION_CONNECTION */;
