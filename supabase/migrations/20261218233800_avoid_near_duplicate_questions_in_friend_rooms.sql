DO $guard$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='tsafrir_private' AND p.proname='group_fresh_questions' AND md5(p.prosrc)='a14ea15f7167f37dbaae70205cfc81a1') THEN RAISE EXCEPTION 'group selector changed; rebase first'; END IF;
END $guard$;
-- Preserve enabled IDs and compatibility limits; diversify by concept as well as ID.
CREATE OR REPLACE FUNCTION tsafrir_private.group_fresh_questions(p_room uuid)
 RETURNS smallint[]
 LANGUAGE sql
 SET search_path TO ''
AS $function$
with participants as materialized (
 select m.uid from tsafrir_private.group_members m where m.code=p_room
), history as materialized (
 select p.uid,h.played,h.questions
 from participants p cross join lateral (
  select played,tie_key,questions from (
   (select g.made_at as played,g.code::text as tie_key,g.deck[1:least(7,g.round+1)] as questions
    from tsafrir_private.group_members m
    join tsafrir_private.group_rooms g on g.code=m.code
    where m.uid=p.uid and g.code<>p_room and g.deck is not null and g.phase in ('play','reveal','done')
    order by g.made_at desc,g.code desc limit 24)
   union all
   (select d.made_at as played,d.code::text as tie_key,d.deck_indices[1:least(7,d.question_no+1)] as questions
    from tsafrir_private.duels d
    where d.host=p.uid and d.deck_indices is not null and d.state in ('playing','finished')
    order by d.made_at desc,d.code desc limit 24)
   union all
   (select d.made_at as played,d.code::text as tie_key,d.deck_indices[1:least(7,d.question_no+1)] as questions
    from tsafrir_private.duels d
    where d.guest=p.uid and d.deck_indices is not null and d.state in ('playing','finished')
    order by d.made_at desc,d.code desc limit 24)
  ) all_games order by played desc,tie_key desc limit 24
 ) h
), concept_alias(question_id, concept) as (
 values (58,330),(330,330),(91,310),(310,310),(98,309),(309,309),
        (105,337),(337,337),(123,318),(318,318),(178,312),(312,312),
        (198,361),(361,361),(270,351),(351,351)
), seen as (
 select coalesce(s.concept,exposed.question_id) as concept,max(h.played) as last_seen,count(distinct h.uid) as viewers
 from history h cross join lateral unnest(h.questions) exposed(question_id)
 left join concept_alias s on s.question_id=exposed.question_id
 group by coalesce(s.concept,exposed.question_id)
), choices as materialized (
 select q.question_id,q.family,coalesce(v.concept,q.question_id) as concept,s.last_seen,s.viewers,random() as roll
 from tsafrir_private.duel_question_registry_v6 q left join concept_alias v using(question_id)
 left join seen s on s.concept=coalesce(v.concept,q.question_id)
 where q.enabled and q.question_id<=359
), concept_order as (
 select *,row_number() over(partition by concept order by roll,question_id) as concept_pick from choices
), family_order as (
 select *,row_number() over(partition by family order by last_seen nulls first,viewers nulls first,roll) as family_pick
 from concept_order
)
select array(
 select question_id from family_order
 order by concept_pick, (last_seen is not null),
   case when last_seen is null then family_pick end,
   last_seen nulls first,viewers nulls first,roll
 limit 7
)::smallint[];
$function$
;
