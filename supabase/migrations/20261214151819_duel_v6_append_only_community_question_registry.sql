-- v6 extends immutable v5 IDs with append-only community-bank slots.
create table tsafrir_private.duel_question_registry_v6 (
 question_id smallint primary key check(question_id between 1 and 5200),
 family text not null,
 enabled boolean not null default true
);
alter table tsafrir_private.duel_question_registry_v6 enable row level security;
revoke all on tsafrir_private.duel_question_registry_v6 from public,anon,authenticated;
insert into tsafrir_private.duel_question_registry_v6(question_id,family) values
(1,'עולם'),
(2,'עולם'),
(3,'עולם'),
(4,'טבע'),
(5,'טבע'),
(6,'טבע'),
(7,'טבע'),
(8,'אוכל'),
(9,'אוכל'),
(10,'אוכל'),
(11,'מוזיקה'),
(12,'חיים'),
(13,'ספורט'),
(14,'מדע'),
(15,'חיים'),
(16,'בית'),
(17,'תחבורה'),
(18,'תרבות'),
(19,'תרבות'),
(20,'תרבות'),
(21,'מדע'),
(22,'מדע'),
(23,'עולם'),
(24,'חיים'),
(25,'חיים'),
(26,'תרבות'),
(27,'טכנולוגיה'),
(28,'תרבות'),
(29,'תרבות'),
(30,'עולם'),
(31,'תחבורה'),
(32,'טבע'),
(33,'מוזיקה'),
(34,'תרבות'),
(35,'תרבות'),
(36,'עולם'),
(37,'ספורט'),
(38,'ספורט'),
(39,'תרבות'),
(40,'טכנולוגיה'),
(41,'מדע'),
(42,'תחבורה'),
(43,'טבע'),
(44,'בית'),
(45,'טכנולוגיה'),
(46,'בית'),
(47,'בית'),
(48,'מדע'),
(49,'טבע'),
(50,'טבע'),
(51,'חיים'),
(52,'חיים'),
(53,'אוכל'),
(54,'אוכל'),
(55,'אוכל'),
(56,'תחבורה'),
(57,'תרבות'),
(58,'מדע'),
(59,'מוזיקה'),
(60,'מוזיקה'),
(61,'מוזיקה'),
(62,'אוכל'),
(63,'אוכל'),
(64,'אוכל'),
(65,'אוכל'),
(66,'טבע'),
(67,'טבע'),
(68,'טבע'),
(69,'טבע'),
(70,'טבע'),
(71,'עולם'),
(72,'עולם'),
(73,'עולם'),
(74,'מדע'),
(75,'מדע'),
(76,'מדע'),
(77,'מדע'),
(78,'ספורט'),
(79,'ספורט'),
(80,'ספורט'),
(81,'חיים'),
(82,'חיים'),
(83,'תרבות'),
(84,'תרבות'),
(85,'תחבורה'),
(86,'טכנולוגיה'),
(87,'בית'),
(88,'בית'),
(89,'בית'),
(90,'חיים'),
(91,'תרבות'),
(92,'תחבורה'),
(93,'אוכל'),
(94,'אוכל'),
(95,'אוכל'),
(96,'אוכל'),
(97,'אוכל'),
(98,'אוכל'),
(99,'אוכל'),
(100,'אוכל'),
(101,'אוכל'),
(102,'אוכל'),
(103,'אוכל'),
(104,'אוכל'),
(105,'מוזיקה'),
(106,'מוזיקה'),
(107,'מוזיקה'),
(108,'מוזיקה'),
(109,'מוזיקה'),
(110,'טבע'),
(111,'טבע'),
(112,'טבע'),
(113,'טבע'),
(114,'טבע'),
(115,'טבע'),
(116,'טבע'),
(117,'טבע'),
(118,'טבע'),
(119,'טבע'),
(120,'עולם'),
(121,'עולם'),
(122,'עולם'),
(123,'עולם'),
(124,'עולם'),
(125,'עולם'),
(126,'עולם'),
(127,'עולם'),
(128,'מדע'),
(129,'מדע'),
(130,'מדע'),
(131,'מדע'),
(132,'מדע'),
(133,'ספורט'),
(134,'ספורט'),
(135,'ספורט'),
(136,'ספורט'),
(137,'ספורט'),
(138,'חיים'),
(139,'חיים'),
(140,'תרבות'),
(141,'תרבות'),
(142,'תרבות'),
(143,'תרבות'),
(144,'תרבות'),
(145,'תרבות'),
(146,'תרבות'),
(147,'תרבות'),
(148,'תרבות'),
(149,'תחבורה'),
(150,'תחבורה'),
(151,'תחבורה'),
(152,'תחבורה'),
(153,'תחבורה'),
(154,'תחבורה'),
(155,'טכנולוגיה'),
(156,'טכנולוגיה'),
(157,'טכנולוגיה'),
(158,'בית'),
(159,'בית'),
(160,'בית'),
(161,'בית'),
(162,'בית'),
(163,'אוכל'),
(164,'עולם'),
(165,'מדע'),
(166,'מוזיקה'),
(167,'ספורט'),
(168,'אוכל'),
(169,'אוכל'),
(170,'אוכל'),
(171,'אוכל'),
(172,'אוכל'),
(173,'אוכל'),
(174,'אוכל'),
(175,'אוכל'),
(176,'אוכל'),
(177,'טבע'),
(178,'טבע'),
(179,'טבע'),
(180,'טבע'),
(181,'טבע'),
(182,'טבע'),
(183,'טבע'),
(184,'טבע'),
(185,'עולם'),
(186,'עולם'),
(187,'עולם'),
(188,'עולם'),
(189,'עולם'),
(190,'עולם'),
(191,'מדע'),
(192,'מדע'),
(193,'מדע'),
(194,'מדע'),
(195,'מדע'),
(196,'ספורט'),
(197,'ספורט'),
(198,'ספורט'),
(199,'ספורט'),
(200,'ספורט'),
(201,'תרבות'),
(202,'תרבות'),
(203,'תרבות'),
(204,'תרבות'),
(205,'תרבות'),
(206,'חיים'),
(207,'חיים'),
(208,'חיים'),
(209,'חיים'),
(210,'חיים'),
(211,'תחבורה'),
(212,'תחבורה'),
(213,'תחבורה'),
(214,'תחבורה'),
(215,'טכנולוגיה'),
(216,'טכנולוגיה'),
(217,'טכנולוגיה'),
(218,'טכנולוגיה'),
(219,'בית'),
(220,'בית'),
(221,'בית'),
(222,'בית'),
(223,'בית'),
(224,'אוכל'),
(225,'טבע'),
(226,'עולם'),
(227,'מדע'),
(228,'ספורט'),
(229,'מוזיקה'),
(230,'תרבות'),
(231,'בית'),
(232,'טכנולוגיה'),
(233,'חיים'),
(234,'תחבורה'),
(235,'אוכל'),
(236,'טבע'),
(237,'עולם'),
(238,'מדע'),
(239,'ספורט'),
(240,'מוזיקה'),
(241,'תרבות'),
(242,'בית'),
(243,'טכנולוגיה'),
(244,'חיים'),
(245,'תחבורה'),
(246,'אוכל'),
(247,'טבע'),
(248,'עולם'),
(249,'מדע'),
(250,'ספורט'),
(251,'מוזיקה'),
(252,'תרבות'),
(253,'בית'),
(254,'טכנולוגיה'),
(255,'חיים'),
(256,'תחבורה'),
(257,'אוכל'),
(258,'טבע'),
(259,'עולם'),
(260,'מדע'),
(261,'ספורט'),
(262,'מוזיקה'),
(263,'תרבות'),
(264,'בית'),
(265,'טכנולוגיה'),
(266,'חיים'),
(267,'אוכל'),
(268,'טבע'),
(269,'עולם'),
(270,'ספורט'),
(271,'מוזיקה'),
(272,'תרבות'),
(273,'בית'),
(274,'טכנולוגיה'),
(275,'חיים'),
(276,'אוכל'),
(277,'טבע'),
(278,'עולם'),
(279,'ספורט'),
(280,'מוזיקה'),
(281,'תרבות'),
(282,'בית'),
(283,'חיים'),
(284,'אוכל'),
(285,'טבע'),
(286,'עולם'),
(287,'ספורט'),
(288,'מוזיקה'),
(289,'תרבות'),
(290,'בית'),
(291,'אוכל'),
(292,'עולם'),
(293,'ספורט'),
(294,'מוזיקה'),
(295,'תרבות'),
(296,'עולם'),
(297,'ספורט'),
(298,'תרבות'),
(299,'עולם'),
(300,'ספורט'),
(301,'תרבות'),
(302,'עולם'),
(303,'ספורט'),
(304,'תרבות'),
(305,'תרבות'),
(306,'תרבות');
CREATE OR REPLACE FUNCTION tsafrir_private.duel_action(p_action text, p_code text, p_target uuid, p_name text, p_res jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 u uuid:=auth.uid(); x tsafrir_private.duels%rowtype;
 code_input text:=upper(trim(coalesce(p_code,'')));
 player_name text:=left(coalesce(nullif(trim(p_name),''),'מכניסט'),16);
 has_clan bool; played jsonb; score int; outcome jsonb;
 previous tsafrir_private.duels%rowtype; rival uuid; rival_code text;
 before_now timestamptz; t int; a text; same_rev integer;
 future_deck boolean:=left(p_action,3)='v6_';
 upgraded boolean:=left(p_action,3) in ('v5_','v6_');
 modern boolean:=left(p_action,3) in ('v4_','v5_','v6_');
 selected_ids smallint[];
 player_look text:='starter';
 hs jsonb; gs jsonb; ix int; skipped jsonb:='{"t":-1,"a":""}'::jsonb;
begin
 if modern then p_action:=substring(p_action from 4); end if;
 if u is null then return jsonb_build_object('error','auth'); end if;
 if upgraded and p_res->>'look' in ('starter','fox','penguin','gurion','astronaut','capybara','axolotl','owl','dragon','shrimp') then
   player_look:=p_res->>'look';
 end if;
 if p_action='history' then
  return coalesce((select jsonb_agg(to_jsonb(z) order by z.played_at desc, z.match_id desc) from (
   select d.code as match_id, coalesce(d.revealed_at,d.made_at) as played_at,
    case when d.host=u then d.guest_name else d.host_name end as opponent,
    (case when d.host=u then d.host_result else d.guest_result end->>'s')::int as mine,
    (case when d.host=u then d.guest_result else d.host_result end->>'s')::int as theirs
   from tsafrir_private.duels d where (d.host=u or d.guest=u) and d.state='finished'
    and d.host_result is not null and d.guest_result is not null
   order by played_at desc, d.code desc limit 50) z),'[]'::jsonb);
 end if;
 if p_action='list' then
  return coalesce((select jsonb_agg(to_jsonb(z)) from (
   select d.code,d.host_name,d.guest_name,d.state,(d.invited=u and d.guest is null and d.host<>u) as invite
   from tsafrir_private.duels d where d.made_at>now()-interval '24 hours'
   and (d.state not in ('waiting','ready') or d.made_at>now()-interval '30 minutes')
   and (modern or left(d.series,3)<>'v4:') and (upgraded or left(d.series,3)<>'v5:') and (future_deck or left(d.series,3)<>'v6:')
   and ((d.invited=u and d.state='waiting') or
        ((d.host=u or d.guest=u) and d.state in ('waiting','ready','playing')))
   order by d.made_at desc limit 12) z),'[]'::jsonb);
 end if;
 if p_action in ('create','create_live') then
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(u::text,717));
  if (select count(*) from tsafrir_private.duels d where d.host=u and d.made_at>now()-interval '1 hour')>=12 then
   return jsonb_build_object('error','limit'); end if;
  if p_target is not null then
   if p_target=u then return jsonb_build_object('error','self'); end if;
   select exists(select 1 from public.scores m join public.scores t on
     m.data->'clan'->>'c'=t.data->'clan'->>'c'
     where m.id=u::text and t.id=p_target::text and coalesce(m.data->'clan'->>'c','')<>'') or
     exists (select 1 from tsafrir_private.friendships f where f.state='accepted' and
       ((f.requester=u and f.recipient=p_target) or (f.recipient=u and f.requester=p_target))) into has_clan;
   if not has_clan then return jsonb_build_object('error','clan'); end if;
   if exists(select 1 from tsafrir_private.duels d where d.host=u and d.invited=p_target
     and ((d.state in ('waiting','ready') and d.made_at>now()-interval '30 minutes') or
       (d.state='playing' and d.made_at>now()-interval '24 hours'))) then
    return jsonb_build_object('error','already_invited'); end if;
  end if;
  code_input:=case when p_action='create_live' then tsafrir_private.short_duel_code() else upper(left(replace(pg_catalog.gen_random_uuid()::text,'-',''),10)) end;
  insert into tsafrir_private.duels(code,series,host,invited,host_name,synced,host_look)
   values (code_input,case when future_deck and p_action='create_live' then 'v6:'||code_input when upgraded and p_action='create_live' then 'v5:'||code_input when modern and p_action='create_live' then 'v4:'||code_input else code_input end,u,p_target,player_name,p_action='create_live',player_look)
   returning * into x;
 else
  if code_input !~ '^([A-F0-9]{10}|[2-9A-HJ-NP-Z]{6})$' then return jsonb_build_object('error','missing'); end if;
  select * into x from tsafrir_private.duels d where d.code=code_input and d.made_at>now()-interval '24 hours' for update;
  if not found then return jsonb_build_object('error','missing'); end if;
  if x.state in ('waiting','ready') and x.made_at<=now()-interval '30 minutes' then
   return jsonb_build_object('error','expired'); end if;
  if p_action='join' and x.state='finished' then return jsonb_build_object('error','unavailable'); end if;
  if not future_deck and left(x.series,3)='v6:' then return jsonb_build_object('error','update_required'); end if;
  if not upgraded and left(x.series,3)='v5:' then return jsonb_build_object('error','update_required'); end if;
  if not modern and left(x.series,3)='v4:' then return jsonb_build_object('error','unavailable'); end if;
  if p_action='join' and u<>x.host and u is distinct from x.guest then
   if x.state<>'waiting' or (x.invited is not null and x.invited<>u) then
    return jsonb_build_object('error','unavailable'); end if;
   if x.invited is not null and x.rematch_of is null and not exists(select 1 from public.scores m join public.scores t on
     m.data->'clan'->>'c'=t.data->'clan'->>'c'
     where m.id=x.host::text and t.id=u::text and coalesce(m.data->'clan'->>'c','')<>'') and
     not exists (select 1 from tsafrir_private.friendships f where f.state='accepted' and
       ((f.requester=u and f.recipient=x.host) or (f.recipient=u and f.requester=x.host))) then
    return jsonb_build_object('error','clan'); end if;
   update tsafrir_private.duels d set guest=u,guest_name=player_name,guest_look=player_look,state='ready',rev=d.rev+1 where d.code=x.code returning * into x;
  elsif p_action='decline' and x.invited=u and x.state='waiting' then
   update tsafrir_private.duels d set state='declined',rev=d.rev+1 where d.code=x.code returning * into x;
  elsif u<>x.host and u is distinct from x.guest then return jsonb_build_object('error','unavailable');
  elsif p_action='friend_request' then
   -- Only the two participants of a completed game may request each other.
   if x.state<>'finished' or x.guest is null or x.host_result is null or x.guest_result is null then
    return jsonb_build_object('error','unavailable'); end if;
   rival:=case when u=x.host then x.guest else x.host end;
   -- Ensure both auth identities still exist; existing profiles and codes remain untouched.
   if not exists(select 1 from auth.users where id=rival) or not exists(select 1 from auth.users where id=u) then
    return jsonb_build_object('error','unavailable'); end if;
   insert into tsafrir_private.friend_profiles(id,code,nickname)
    select p.id,upper(left(replace(pg_catalog.gen_random_uuid()::text,'-',''),16)),
     left(coalesce(nullif(btrim(p.nickname),''),'מכניסט'),16)
    from (values (x.host,x.host_name),(x.guest,x.guest_name)) p(id,nickname)
    where not exists(select 1 from tsafrir_private.friend_profiles q where q.id=p.id)
    order by p.id on conflict(id) do nothing;
   select p.code into rival_code from tsafrir_private.friend_profiles p where p.id=rival;
   -- Reuse the existing consent flow, per-sender quota, and decline cooldown.
   return tsafrir_private.friends_action('request',rival_code,null,player_name);
  elsif p_action='start' then
   if x.host<>u or x.state<>'ready' then return jsonb_build_object('error','not_ready'); end if;
   if left(x.series,3) in ('v5:','v6:') then
    -- Serialize starts that share a participant, in stable order.
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(least(x.host,x.guest)::text,819));
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(greatest(x.host,x.guest)::text,819));
    select array_agg(chosen.question_id::smallint order by chosen.roll) into selected_ids from (
      with recent as materialized (
       (select d.deck_indices from tsafrir_private.duels d
        where d.deck_started_at is not null and (d.host=x.host or d.guest=x.host)
        order by d.deck_started_at desc,d.code desc limit case when left(x.series,3)='v6:' then 15 else 10 end)
       union all
       (select d.deck_indices from tsafrir_private.duels d
        where d.deck_started_at is not null and (d.host=x.guest or d.guest=x.guest)
        order by d.deck_started_at desc,d.code desc limit case when left(x.series,3)='v6:' then 15 else 10 end)
      ), eligible as (
       select item.question_id,item.family,random() as roll
       from (
        select v.question_id,v.family::text as family
        from unnest(array[9,9,9,4,4,4,4,1,1,1,7,3,8,6,3,2,10,11,11,11,6,6,9,3,3,11,5,11,11,9,10,4,7,11,11,9,8,8,11,5,6,10,4,2,5,2,2,6,4,4,3,3,1,1,1,10,11,6,7,7,7,1,1,1,1,4,4,4,4,4,9,9,9,6,6,6,6,8,8,8,3,3,11,11,10,5,2,2,2,3,11,10,1,1,1,1,1,1,1,1,1,1,1,1,7,7,7,7,7,4,4,4,4,4,4,4,4,4,4,9,9,9,9,9,9,9,9,6,6,6,6,6,8,8,8,8,8,3,3,11,11,11,11,11,11,11,11,11,10,10,10,10,10,10,5,5,5,2,2,2,2,2,1,9,6,7,8,1,1,1,1,1,1,1,1,1,4,4,4,4,4,4,4,4,9,9,9,9,9,9,6,6,6,6,6,8,8,8,8,8,11,11,11,11,11,3,3,3,3,3,10,10,10,10,5,5,5,5,2,2,2,2,2]::smallint[]) with ordinality as v(family,question_id)
        where left(x.series,3)='v5:'
        union all
        select q.question_id::bigint,q.family from tsafrir_private.duel_question_registry_v6 q
        where left(x.series,3)='v6:' and q.enabled
       ) item
       where not exists (select 1 from recent r where item.question_id = any(r.deck_indices))
      ), diversified as (
       select *,row_number() over (partition by family order by roll) as family_pick from eligible
      )
      select question_id,roll from diversified order by family_pick,roll limit 7
    ) chosen;
    if coalesce(cardinality(selected_ids),0) <> 7 then return jsonb_build_object('error','network'); end if;
   end if;
   update tsafrir_private.duels d set state='playing',deck_indices=selected_ids,
       deck_started_at=case when selected_ids is not null then clock_timestamp() end,due_at=case when d.synced then clock_timestamp()+interval '35 seconds' end,rev=d.rev+1 where d.code=x.code returning * into x;
  elsif p_action='rematch' then
   if x.state<>'finished' then return jsonb_build_object('error','not_ready'); end if;
   previous:=x;
   select * into x from tsafrir_private.duels d where d.rematch_of=previous.code;
   if not found then
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(u::text,717));
    if (select count(*) from tsafrir_private.duels d where d.host=u and d.made_at>now()-interval '1 hour')>=12 then
     return jsonb_build_object('error','limit'); end if;
    rival:=case when u=previous.host then previous.guest else previous.host end;
    insert into tsafrir_private.duels(code,series,round_no,host,invited,host_name,rematch_of,synced,host_look)
     values (case when previous.synced then tsafrir_private.short_duel_code() else upper(left(replace(pg_catalog.gen_random_uuid()::text,'-',''),10)) end,previous.series,previous.round_no+1,u,rival,player_name,previous.code,previous.synced,player_look) returning * into x;
   elsif not future_deck and left(x.series,3)='v6:' then return jsonb_build_object('error','update_required');
   elsif not upgraded and left(x.series,3)='v5:' then return jsonb_build_object('error','update_required');
   elsif x.state in ('waiting','ready') and x.made_at<=now()-interval '30 minutes' then
    return jsonb_build_object('error','expired');
   elsif x.state not in ('waiting','ready','playing') then
    return jsonb_build_object('error','unavailable');
   elsif u<>x.host and x.guest is distinct from u then
    if x.state<>'waiting' or x.invited is distinct from u then return jsonb_build_object('error','unavailable'); end if;
    update tsafrir_private.duels d set guest=u,guest_name=player_name,guest_look=player_look,state='ready',rev=d.rev+1 where d.code=x.code returning * into x;
   end if;
  elsif p_action='cancel' then
   if (x.host<>u and u is distinct from x.guest) or x.state not in ('waiting','ready','playing') then
    return jsonb_build_object('error','unavailable'); end if;
   update tsafrir_private.duels d set state='cancelled',rev=d.rev+1 where d.code=x.code returning * into x;
  elsif x.synced and p_action in ('state','turn','next') then
   if x.state='playing' then
    before_now:=clock_timestamp(); same_rev:=x.rev; ix:=x.question_no;
    if x.revealed_at is null then
     if p_action='turn' and before_now<x.due_at and p_res->>'i'=ix::text
       and ((u=x.host and jsonb_array_length(x.host_turns)=ix) or
            (u=x.guest and jsonb_array_length(x.guest_turns)=ix)) then
       if jsonb_typeof(p_res->'t') is distinct from 'number' or p_res->>'t' !~ '^(-1|[0-5])$'
          or jsonb_typeof(p_res->'a') is distinct from 'string'
          or length(p_res->>'a')>60 or (p_res->>'t'<>'-1' and btrim(p_res->>'a')='') then
         return jsonb_build_object('error','bad_score');
       end if;
       t:=(p_res->>'t')::int; a:=case when t=-1 then '' else btrim(p_res->>'a') end;
       played:=jsonb_build_array(jsonb_build_object('t',t,'a',a));
       if u=x.host then x.host_turns:=x.host_turns||played; else x.guest_turns:=x.guest_turns||played; end if;
       x.rev:=x.rev+1;
     end if;
     if before_now>=x.due_at or (jsonb_array_length(x.host_turns)>ix and jsonb_array_length(x.guest_turns)>ix) then
      if jsonb_array_length(x.host_turns)=ix then x.host_turns:=x.host_turns||jsonb_build_array(skipped); end if;
      if jsonb_array_length(x.guest_turns)=ix then x.guest_turns:=x.guest_turns||jsonb_build_array(skipped); end if;
      x.revealed_at:=before_now; x.rev:=x.rev+1;
      if ix=6 then
       select jsonb_build_object('s',sum((array[0,10,15,30,60,85,100])[(j->>'t')::int+2]),'res',jsonb_agg(j->'t' order by n)) into hs from jsonb_array_elements(x.host_turns) with ordinality k(j,n);
       select jsonb_build_object('s',sum((array[0,10,15,30,60,85,100])[(j->>'t')::int+2]),'res',jsonb_agg(j->'t' order by n)) into gs from jsonb_array_elements(x.guest_turns) with ordinality k(j,n);
       x.host_result:=hs; x.guest_result:=gs; x.state:='finished';
      end if;
     end if;
    elsif p_action='next' and p_res->>'i'=ix::text then
     if u=x.host and not x.host_ready then x.host_ready:=true; x.rev:=x.rev+1; end if;
     if u=x.guest and not x.guest_ready then x.guest_ready:=true; x.rev:=x.rev+1; end if;
     if x.host_ready and x.guest_ready then
      x.question_no:=ix+1; x.due_at:=before_now+interval '35 seconds'; x.revealed_at:=null; x.host_ready:=false; x.guest_ready:=false;
      x.rev:=x.rev+1;
     end if;
    end if;
    if x.rev<>same_rev then
     update tsafrir_private.duels set question_no=x.question_no,due_at=x.due_at,revealed_at=x.revealed_at,
      host_turns=x.host_turns,guest_turns=x.guest_turns,host_ready=x.host_ready,guest_ready=x.guest_ready,
      rev=x.rev,host_result=x.host_result,guest_result=x.guest_result,state=x.state where code=x.code;
    end if;
   end if;
  elsif p_action='finish' and not x.synced then
   if x.state not in ('playing','finished') then return jsonb_build_object('error','not_ready'); end if;
   if (u=x.host and x.host_result is null) or (u=x.guest and x.guest_result is null) then
    if jsonb_typeof(p_res) is distinct from 'array' then
      return jsonb_build_object('error','bad_score'); end if;
    if jsonb_array_length(p_res)<>7 then
      return jsonb_build_object('error','bad_score'); end if;
    if exists (select 1 from jsonb_array_elements(p_res) as e(v)
               where jsonb_typeof(e.v)<>'number' or e.v::text !~ '^(-1|[0-5])$') then
      return jsonb_build_object('error','bad_score'); end if;
    select sum((array[0,10,15,30,60,85,100])[value::int+2])::int into score
      from jsonb_array_elements_text(p_res);
    played:=jsonb_build_object('s',score,'res',p_res);
    update tsafrir_private.duels d set
     host_result=case when u=x.host then played else d.host_result end,
     guest_result=case when u=x.guest then played else d.guest_result end,
     state=case when (u=x.host and d.guest_result is not null) or (u=x.guest and d.host_result is not null) then 'finished' else d.state end
     where d.code=x.code returning * into x;
   end if;
  elsif p_action not in ('join','state') then
   return jsonb_build_object('error','unavailable');
  end if;
 end if;
 outcome:=jsonb_build_object('code',x.code,'series',x.series,'round_no',x.round_no,'state',x.state,'host',u=x.host,'host_name',x.host_name,
  'guest_name',x.guest_name,'host_look',x.host_look,'guest_look',x.guest_look,'deck',x.deck_indices,'clan',x.invited is not null,'rematch_of',x.rematch_of,
  'mine',case when u=x.host then x.host_result else x.guest_result end,
  'other_finished',case when u=x.host then x.guest_result is not null else x.host_result is not null end);
 if x.synced then
  ix:=x.question_no;
  outcome:=outcome||jsonb_build_object('synced',true,'rev',x.rev,'i',ix,'reveal',x.revealed_at is not null,
   'ms_left',greatest(0,ceil(extract(epoch from (x.due_at-clock_timestamp()))*1000)),
   'host_sent',jsonb_array_length(x.host_turns)>ix,'guest_sent',jsonb_array_length(x.guest_turns)>ix,
   'host_ready',x.host_ready,'guest_ready',x.guest_ready,
   'host_turns',case when x.revealed_at is null then x.host_turns-ix else x.host_turns end,
   'guest_turns',case when x.revealed_at is null then x.guest_turns-ix else x.guest_turns end);
 end if;
 if x.state='finished' then outcome:=outcome||jsonb_build_object('host_result',x.host_result,'guest_result',x.guest_result); end if;
 return outcome;
end;
$function$;
