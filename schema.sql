-- Run as a MySQL admin: mysql -u root -p < schema.sql
-- Run on a fresh database. Back up existing data before resetting.
CREATE DATABASE IF NOT EXISTS `library` CHARACTER SET utf8mb4;
USE `library`;

-- Create tables
CREATE TABLE IF NOT EXISTS author (
  id INT AUTO_INCREMENT PRIMARY KEY,
  first_name VARCHAR(45) NOT NULL,
  last_name VARCHAR(45) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS users (
  id INT AUTO_INCREMENT PRIMARY KEY,
  first_name VARCHAR(45) NOT NULL,
  last_name VARCHAR(45) NOT NULL,
  email VARCHAR(250) NOT NULL UNIQUE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS book (
  id INT AUTO_INCREMENT PRIMARY KEY,
  title VARCHAR(45) NOT NULL,
  publish_date DATE NOT NULL,
  genre VARCHAR(45) NOT NULL,
  page_count INT NOT NULL,
  author_id INT NOT NULL,
  INDEX fk_book_author2_idx (author_id),
  CONSTRAINT fk_book_author2 FOREIGN KEY (author_id) REFERENCES author (id),
  CONSTRAINT chk_book_length CHECK (page_count > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS cd (
  id INT AUTO_INCREMENT PRIMARY KEY,
  title VARCHAR(45) NOT NULL,
  publish_date DATE NOT NULL,
  genre VARCHAR(45) NOT NULL,
  song_length INT NOT NULL,
  author_id INT NOT NULL,
  INDEX fk_cd_author1_idx (author_id),
  CONSTRAINT fk_cd_author1 FOREIGN KEY (author_id) REFERENCES author (id),
  CONSTRAINT chk_cd_length CHECK (song_length > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS checkouts (
  id INT AUTO_INCREMENT PRIMARY KEY,
  checkout_date DATE NOT NULL,
  return_date DATE DEFAULT NULL,
  cd_id INT DEFAULT NULL,
  book_id INT DEFAULT NULL,
  users_id INT NOT NULL,
  UNIQUE INDEX uq_active_book ((CASE WHEN return_date IS NULL THEN book_id ELSE NULL END)),
  UNIQUE INDEX uq_active_cd ((CASE WHEN return_date IS NULL THEN cd_id ELSE NULL END)),
  INDEX fk_checkouts_book_idx (book_id),
  INDEX fk_checkouts_users1_idx (users_id),
  INDEX fk_checkouts_cd1_idx (cd_id),
  CONSTRAINT fk_checkouts_book FOREIGN KEY (book_id) REFERENCES book (id),
  CONSTRAINT fk_checkouts_cd1 FOREIGN KEY (cd_id) REFERENCES cd (id),
  CONSTRAINT fk_checkouts_users1 FOREIGN KEY (users_id) REFERENCES users (id),
  CONSTRAINT chk_checkout_item CHECK ((book_id IS NOT NULL AND cd_id IS NULL) OR (book_id IS NULL AND cd_id IS NOT NULL)),
  CONSTRAINT chk_checkout_dates CHECK (return_date IS NULL OR return_date >= checkout_date)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Library Catalog View for books and CDs
CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_library_catalog AS
SELECT 'Book' AS media_type,
       b.id AS item_id,
       b.title AS title,
       CONCAT(a.first_name, ' ', a.last_name) AS author_name,
       b.genre AS genre,
       b.publish_date AS publish_date,
       CONCAT(b.page_count, ' pages') AS length_info
FROM book b LEFT JOIN author a ON b.author_id = a.id
UNION ALL
SELECT 'CD' AS media_type,
       c.id AS item_id,
       c.title AS title,
       CONCAT(a.first_name, ' ', a.last_name) AS author_name,
       c.genre AS genre,
       c.publish_date AS publish_date,
       CAST(c.song_length AS CHAR CHARACTER SET utf8mb4) AS length_info
FROM cd c LEFT JOIN author a ON c.author_id = a.id;


DROP FUNCTION IF EXISTS fn_get_checkout_status;
DELIMITER //

CREATE FUNCTION fn_get_checkout_status(p_checkout_id INT) 
RETURNS VARCHAR(50)
NOT DETERMINISTIC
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
END //

DELIMITER ;

USE `library`;

DROP PROCEDURE IF EXISTS get_user_overdue;

DELIMITER //

CREATE PROCEDURE get_user_overdue
(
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
END//

DELIMITER ;


DROP PROCEDURE IF EXISTS add_item_with_author;

DELIMITER //

CREATE PROCEDURE add_item_with_author
(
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
END//

DELIMITER ;

CALL add_item_with_author("CD", "Test", "1990-01-01", "Pop", 45, "Singer", "McLara");
CALL add_item_with_author("book", "Fahrenheit 451", "2013-01-01", "Dystopian", 1112, "Ray", "Bradbury"); # note: probably inaccurate information
SELECT * FROM v_library_catalog;

# Should fail and rollback
CALL add_item_with_author("Invalid", "Nothin", "1990-01-01", "Pop", 45, "Odysseus", "Void");
#SELECT * FROM author;

-- Least-privilege account for the web app (change the password!)
-- If webapp already exists, its password stays the same.
-- Change webapp password in .env. to the password you choose below
CREATE USER IF NOT EXISTS 'webapp'@'localhost' IDENTIFIED BY 'ChangeMe!123';
GRANT SELECT, INSERT, UPDATE, DELETE ON library.users TO 'webapp'@'localhost';
GRANT SELECT ON library.book TO 'webapp'@'localhost';
GRANT SELECT ON library.author TO 'webapp'@'localhost';
GRANT SELECT ON library.cd TO 'webapp'@'localhost';
GRANT SELECT, INSERT, UPDATE, DELETE ON library.checkouts TO 'webapp'@'localhost';
GRANT SELECT ON library.v_library_catalog TO 'webapp'@'localhost';
GRANT EXECUTE ON FUNCTION library.fn_get_checkout_status TO 'webapp'@'localhost';
FLUSH PRIVILEGES;
