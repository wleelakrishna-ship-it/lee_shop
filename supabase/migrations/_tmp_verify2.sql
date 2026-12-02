update lee_sale_sales set owner_uid = 'a625adce-7e33-4a77-b9b4-0fd4871e13e7' where owner_uid = '4jEIvFgexwPFCH3lmKRllr9Itmt1';
select count(*) as new_uid_count from lee_sale_sales where owner_uid = 'a625adce-7e33-4a77-b9b4-0fd4871e13e7';
select count(*) as old_uid_count from lee_sale_sales where owner_uid = '4jEIvFgexwPFCH3lmKRllr9Itmt1';