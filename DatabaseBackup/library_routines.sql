-- MySQL dump 10.13  Distrib 8.0.46, for Win64 (x86_64)
--
-- Host: localhost    Database: library
-- ------------------------------------------------------
-- Server version	8.0.46

/*!40101 SET @OLD_CHARACTER_SET_CLIENT=@@CHARACTER_SET_CLIENT */;
/*!40101 SET @OLD_CHARACTER_SET_RESULTS=@@CHARACTER_SET_RESULTS */;
/*!40101 SET @OLD_COLLATION_CONNECTION=@@COLLATION_CONNECTION */;
/*!50503 SET NAMES utf8 */;
/*!40103 SET @OLD_TIME_ZONE=@@TIME_ZONE */;
/*!40103 SET TIME_ZONE='+00:00' */;
/*!40014 SET @OLD_UNIQUE_CHECKS=@@UNIQUE_CHECKS, UNIQUE_CHECKS=0 */;
/*!40014 SET @OLD_FOREIGN_KEY_CHECKS=@@FOREIGN_KEY_CHECKS, FOREIGN_KEY_CHECKS=0 */;
/*!40101 SET @OLD_SQL_MODE=@@SQL_MODE, SQL_MODE='NO_AUTO_VALUE_ON_ZERO' */;
/*!40111 SET @OLD_SQL_NOTES=@@SQL_NOTES, SQL_NOTES=0 */;

--
-- Temporary view structure for view `v_library_catalog`
--

DROP TABLE IF EXISTS `v_library_catalog`;
/*!50001 DROP VIEW IF EXISTS `v_library_catalog`*/;
SET @saved_cs_client     = @@character_set_client;
/*!50503 SET character_set_client = utf8mb4 */;
/*!50001 CREATE VIEW `v_library_catalog` AS SELECT 
 1 AS `media_type`,
 1 AS `item_id`,
 1 AS `title`,
 1 AS `author_name`,
 1 AS `genre`,
 1 AS `publish_date`,
 1 AS `length_info`*/;
SET character_set_client = @saved_cs_client;

--
-- Final view structure for view `v_library_catalog`
--

/*!50001 DROP VIEW IF EXISTS `v_library_catalog`*/;
/*!50001 SET @saved_cs_client          = @@character_set_client */;
/*!50001 SET @saved_cs_results         = @@character_set_results */;
/*!50001 SET @saved_col_connection     = @@collation_connection */;
/*!50001 SET character_set_client      = utf8mb4 */;
/*!50001 SET character_set_results     = utf8mb4 */;
/*!50001 SET collation_connection      = utf8mb4_0900_ai_ci */;
/*!50001 CREATE ALGORITHM=UNDEFINED */
/*!50013 DEFINER=`root`@`localhost` SQL SECURITY INVOKER */
/*!50001 VIEW `v_library_catalog` AS select 'Book' AS `media_type`,`b`.`id` AS `item_id`,`b`.`title` AS `title`,concat(`a`.`first_name`,' ',`a`.`last_name`) AS `author_name`,`b`.`genre` AS `genre`,`b`.`publish_date` AS `publish_date`,concat(`b`.`page_count`,' pages') AS `length_info` from (`book` `b` left join `author` `a` on((`b`.`author_id` = `a`.`id`))) union all select 'CD' AS `media_type`,`c`.`id` AS `item_id`,`c`.`title` AS `title`,concat(`a`.`first_name`,' ',`a`.`last_name`) AS `author_name`,`c`.`genre` AS `genre`,`c`.`publish_date` AS `publish_date`,cast(`c`.`song_length` as char charset utf8mb4) AS `length_info` from (`cd` `c` left join `author` `a` on((`c`.`author_id` = `a`.`id`))) */;
/*!50001 SET character_set_client      = @saved_cs_client */;
/*!50001 SET character_set_results     = @saved_cs_results */;
/*!50001 SET collation_connection      = @saved_col_connection */;

--
-- Dumping events for database 'library'
--

--
-- Dumping routines for database 'library'
--
/*!50003 DROP FUNCTION IF EXISTS `fn_get_checkout_status` */;
/*!50003 SET @saved_cs_client      = @@character_set_client */ ;
/*!50003 SET @saved_cs_results     = @@character_set_results */ ;
/*!50003 SET @saved_col_connection = @@collation_connection */ ;
/*!50003 SET character_set_client  = utf8mb4 */ ;
/*!50003 SET character_set_results = utf8mb4 */ ;
/*!50003 SET collation_connection  = utf8mb4_0900_ai_ci */ ;
/*!50003 SET @saved_sql_mode       = @@sql_mode */ ;
/*!50003 SET sql_mode              = 'ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION' */ ;
DELIMITER ;;
CREATE DEFINER=`root`@`localhost` FUNCTION `fn_get_checkout_status`(p_checkout_id INT) RETURNS varchar(50) CHARSET utf8mb4
    READS SQL DATA
BEGIN
    DECLARE v_checkout_date DATE;
    DECLARE v_return_date DATE;
    DECLARE v_status VARCHAR(50);

    SELECT checkout_date, return_date 
    INTO v_checkout_date, v_return_date
    FROM checkouts 
    WHERE id = p_checkout_id;

    IF v_checkout_date IS NULL THEN
        SET v_status = 'Record Not Found';
    ELSEIF v_return_date IS NOT NULL THEN
        SET v_status = 'Returned';
    ELSEIF DATEDIFF(CURDATE(), v_checkout_date) > 14 THEN
        SET v_status = CONCAT('Overdue by ', DATEDIFF(CURDATE(), v_checkout_date) - 14, ' days');
    ELSE
        SET v_status = 'Active';
    END IF;

    RETURN v_status;
END ;;
DELIMITER ;
/*!50003 SET sql_mode              = @saved_sql_mode */ ;
/*!50003 SET character_set_client  = @saved_cs_client */ ;
/*!50003 SET character_set_results = @saved_cs_results */ ;
/*!50003 SET collation_connection  = @saved_col_connection */ ;
/*!50003 DROP PROCEDURE IF EXISTS `add_item_with_author` */;
/*!50003 SET @saved_cs_client      = @@character_set_client */ ;
/*!50003 SET @saved_cs_results     = @@character_set_results */ ;
/*!50003 SET @saved_col_connection = @@collation_connection */ ;
/*!50003 SET character_set_client  = utf8mb4 */ ;
/*!50003 SET character_set_results = utf8mb4 */ ;
/*!50003 SET collation_connection  = utf8mb4_0900_ai_ci */ ;
/*!50003 SET @saved_sql_mode       = @@sql_mode */ ;
/*!50003 SET sql_mode              = 'ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION' */ ;
DELIMITER ;;
CREATE DEFINER=`root`@`localhost` PROCEDURE `add_item_with_author`(
	item_type			VARCHAR(10),
	title				VARCHAR(45),
    publish_date		DATE,
    genre				VARCHAR(45),
    size				INT,
    author_first_name	VARCHAR(45),
    author_last_name	VARCHAR(45)
)
BEGIN
	DECLARE sql_error BOOL DEFAULT FALSE;
    DECLARE author_id_param INT DEFAULT -1;
    
    DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
		SET sql_error = TRUE;
    
    SELECT id
		INTO author_id_param
        FROM author
        WHERE author_first_name = first_name AND author_last_name = last_name;
	
    START TRANSACTION;
	
    IF author_id_param = -1 THEN
		INSERT INTO author (first_name, last_name) VALUES (author_first_name, author_last_name);
        
        SELECT id
			INTO author_id_param
			FROM author
			WHERE author_first_name = first_name;
	END IF;
	
    IF item_type = "book" THEN
		INSERT INTO book (title, publish_date, genre, page_count, author_id) VALUES (title, publish_date, genre, size, author_id_param);
	ELSEIF item_type = "CD" THEN
		INSERT INTO cd (title, publish_date, genre, song_length, author_id) VALUES (title, publish_date, genre, size, author_id_param);
	ELSE
		SET sql_error = TRUE;
	END IF;
    
    IF sql_error = false THEN
        COMMIT;
	ELSE
		ROLLBACK;
    END IF;
END ;;
DELIMITER ;
/*!50003 SET sql_mode              = @saved_sql_mode */ ;
/*!50003 SET character_set_client  = @saved_cs_client */ ;
/*!50003 SET character_set_results = @saved_cs_results */ ;
/*!50003 SET collation_connection  = @saved_col_connection */ ;
/*!50003 DROP PROCEDURE IF EXISTS `get_user_overdue` */;
/*!50003 SET @saved_cs_client      = @@character_set_client */ ;
/*!50003 SET @saved_cs_results     = @@character_set_results */ ;
/*!50003 SET @saved_col_connection = @@collation_connection */ ;
/*!50003 SET character_set_client  = utf8mb4 */ ;
/*!50003 SET character_set_results = utf8mb4 */ ;
/*!50003 SET collation_connection  = utf8mb4_0900_ai_ci */ ;
/*!50003 SET @saved_sql_mode       = @@sql_mode */ ;
/*!50003 SET sql_mode              = 'ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION' */ ;
DELIMITER ;;
CREATE DEFINER=`root`@`localhost` PROCEDURE `get_user_overdue`(
    first_name	VARCHAR(45),
    last_name	VARCHAR(45)
)
BEGIN
	SELECT
		b.title,
		DATEDIFF(CURRENT_DATE(), c.return_date) AS days_overdue
	FROM users as u, book AS b, checkouts as c
    WHERE c.book_id = b.id AND c.users_id = u.id
    AND u.first_name = first_name AND u.last_name = last_name
    AND DATEDIFF(CURRENT_DATE(), c.return_date) > 0;
END ;;
DELIMITER ;
/*!50003 SET sql_mode              = @saved_sql_mode */ ;
/*!50003 SET character_set_client  = @saved_cs_client */ ;
/*!50003 SET character_set_results = @saved_cs_results */ ;
/*!50003 SET collation_connection  = @saved_col_connection */ ;
/*!40103 SET TIME_ZONE=@OLD_TIME_ZONE */;

/*!40101 SET SQL_MODE=@OLD_SQL_MODE */;
/*!40014 SET FOREIGN_KEY_CHECKS=@OLD_FOREIGN_KEY_CHECKS */;
/*!40014 SET UNIQUE_CHECKS=@OLD_UNIQUE_CHECKS */;
/*!40101 SET CHARACTER_SET_CLIENT=@OLD_CHARACTER_SET_CLIENT */;
/*!40101 SET CHARACTER_SET_RESULTS=@OLD_CHARACTER_SET_RESULTS */;
/*!40101 SET COLLATION_CONNECTION=@OLD_COLLATION_CONNECTION */;
/*!40111 SET SQL_NOTES=@OLD_SQL_NOTES */;

-- Dump completed on 2026-12-08 20:10:31
