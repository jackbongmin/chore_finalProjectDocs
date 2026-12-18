-- app.user_account 사번·이메일 규칙 변경 (2026-12-17)
--
-- 사번 규칙: 입사년도 뒤 2자리 + 그해 입사 순번 4자리 (숫자 6자리)
--   예) 2017년 첫 번째 입사 170001, 2021년 두 번째 입사 210002
--   역할·부서는 넣지 않는다 (진급·부서 이동해도 사번은 그대로)
--   순번 9001 이후는 테스트 전용 계정
-- 이메일 규칙: 사번@premis.example
--
-- 바꾸지 않는 것
--   id: 그대로라 approval, upload_batch, user_building 등 다른 표의 참조는 영향 없음
--   keycloak_sub: 그대로. 로컬 Keycloak 계정 id를 이 값에 맞춰 만들었음 (로그인하면 이 행과 연결됨)
--
-- 실행: DBeaver에서 이 파일 내용을 붙여 넣고 "스크립트 실행"(Alt + X)
--       마지막 확인에서 오류가 나면 commit 되지 않는다 (아무것도 안 바뀜)
--       오류로 멈췄다면 rollback; 을 한 번 실행해서 열린 변경을 닫는다
--       두 번 실행해도 안전하다 (두 번째는 UPDATE 0, INSERT 0 0)

begin;

-- 1) 더미 10명: 사번·이메일 변경 (각 줄 UPDATE 1 이 나와야 함)
update app.user_account set username = '120001', email = '120001@premis.example', updated_at = now() where id = 1  and username = 'E1001';
update app.user_account set username = '150001', email = '150001@premis.example', updated_at = now() where id = 2  and username = 'E1002';
update app.user_account set username = '180001', email = '180001@premis.example', updated_at = now() where id = 3  and username = 'A2001';
update app.user_account set username = '210001', email = '210001@premis.example', updated_at = now() where id = 4  and username = 'A2002';
update app.user_account set username = '170001', email = '170001@premis.example', updated_at = now() where id = 5  and username = 'P3001';
update app.user_account set username = '190001', email = '190001@premis.example', updated_at = now() where id = 6  and username = 'P3002';
update app.user_account set username = '210002', email = '210002@premis.example', updated_at = now() where id = 7  and username = 'P3003';
update app.user_account set username = '240001', email = '240001@premis.example', updated_at = now() where id = 8  and username = 'P3004';
update app.user_account set username = '200001', email = '200001@premis.example', updated_at = now() where id = 9  and username = 'S9001';
update app.user_account set username = '230001', email = '230001@premis.example', updated_at = now() where id = 10 and username = 'S9002';

-- 2) 팀원 4명 추가 (이미 있으면 건너뜀)
insert into app.user_account (keycloak_sub, username, name, email, role) values
    ('aae1616d-5ebf-4c3d-8650-661e927d9254', '260001', '김암',   '260001@premis.example', 'EXECUTIVE'),
    ('a0da2e5b-95b0-4f99-b0f0-ac8c1a021fd2', '260002', '김주형', '260002@premis.example', 'PM'),
    ('cd8ae74e-9dd3-40b4-94f9-ca7dac713bea', '260003', '이관용', '260003@premis.example', 'ACCOUNTANT'),
    ('79eeb9dd-8f00-4414-b6e4-2836ed9f60f1', '260004', '백종민', '260004@premis.example', 'ADMIN')
on conflict do nothing;

-- 3) 확인: 영문 사번이 남아 있으면 오류를 내서 전체를 되돌린다
do $$
begin
    if exists (select 1 from app.user_account where username !~ '^[0-9]{6}$') then
        raise exception '규칙에 안 맞는 사번이 남아 있음 → 변경 취소';
    end if;
end $$;

commit;

-- 4) 결과 보기 (14행)
select id, username, name, email, role from app.user_account order by username;


-- 되돌리기 (필요할 때만, 주석을 풀고 실행)
-- begin;
-- update app.user_account set username = 'E1001', email = 'e1001@premis.example' where id = 1;
-- update app.user_account set username = 'E1002', email = 'e1002@premis.example' where id = 2;
-- update app.user_account set username = 'A2001', email = 'a2001@premis.example' where id = 3;
-- update app.user_account set username = 'A2002', email = 'a2002@premis.example' where id = 4;
-- update app.user_account set username = 'P3001', email = 'p3001@premis.example' where id = 5;
-- update app.user_account set username = 'P3002', email = 'p3002@premis.example' where id = 6;
-- update app.user_account set username = 'P3003', email = 'p3003@premis.example' where id = 7;
-- update app.user_account set username = 'P3004', email = 'p3004@premis.example' where id = 8;
-- update app.user_account set username = 'S9001', email = 's9001@premis.example' where id = 9;
-- update app.user_account set username = 'S9002', email = 's9002@premis.example' where id = 10;
-- delete from app.user_account where username in ('260001', '260002', '260003', '260004');
-- commit;
