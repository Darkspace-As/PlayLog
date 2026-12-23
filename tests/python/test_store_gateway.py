"""Public Steam gateway, offline fixtures; no private credentials or live calls."""
import io,json,threading,time,unittest
from concurrent.futures import ThreadPoolExecutor
from urllib.error import HTTPError
from unittest.mock import patch
from playlog_core import store_catalog as store

class StoreGatewayTests(unittest.TestCase):
    def setUp(self):
        store.cache.clear();store.blocked_until.clear();store.inflight.clear()
        self.addCleanup(store.cache.clear);self.addCleanup(store.blocked_until.clear)
    def test_same_query_concurrent_clients_share_one_request(self):
        gate=threading.Event();entered=threading.Event()
        def response(*args,**kwargs):
            entered.set()
            if not gate.wait(3):raise RuntimeError('test gate')
            return io.BytesIO(b'{"response":{"result":1,"player_count":90}}')
        with patch.object(store.opener,'open',side_effect=response) as upstream:
            with ThreadPoolExecutor(4) as pool:
                first=pool.submit(store.players,77)
                self.assertTrue(entered.wait(2))
                others=[pool.submit(store.players,77) for _ in range(3)]
                gate.set()
                values=[x.result(timeout=4) for x in [first,*others]]
            self.assertEqual(upstream.call_count,1)
            self.assertEqual(values,[values[0]]*4)
            self.assertEqual(store.players(77),values[0])
            self.assertEqual(upstream.call_count,1)
        self.assertFalse(store.inflight)
    def test_rate_limit_is_endpoint_scoped_and_retry_after_respected(self):
        def response(req,**kwargs):
            if 'IUserReviewsService' in req.full_url:
                raise HTTPError(req.full_url,429,'limited',{'Retry-After':'180'},None)
            return io.BytesIO(b'{"response":{"result":1,"player_count":0}}')
        with patch.object(store.opener,'open',side_effect=response) as upstream:
            with self.assertRaises(store.Throttled):store.reviews(12,'all','0','*','0')
            self.assertGreater(store.blocked_until['reviews']-time.monotonic(),170)
            with self.assertRaises(store.Throttled):store.reviews(14,'all','0','*','0')
            self.assertEqual(store.players(12)['players'],0)
            self.assertEqual(upstream.call_count,2)
        self.assertFalse(store.inflight)
    def test_dlc_detail_preserves_parent_and_excludes_from_browse(self):
        raw={'steam_appid':123,'name':'Expansion','type':'dlc','fullgame':{'appid':'456'},'categories':[{'id':27,'description':'Cross-Platform Multiplayer'}]}
        self.assertIsNone(store.item(raw))
        detail=store.item(raw,include_dlc=True)
        self.assertEqual((detail['product_type'],detail['parent_app_id']),('dlc',456))
        with patch.object(store,'fetch',return_value={'123':{'success':True,'data':raw},'_playlog_received':100}):
            self.assertEqual(store.details(123,'cn')['parent_app_id'],456)
        with patch.object(store,'fetch',return_value={'124':{'success':True,'data':raw}}):
            with self.assertRaises(store.Unavailable):store.details(124,'cn')

    def test_deck_requires_exact_product_and_valid_enum(self):
        with patch.object(store,'fetch',return_value={'success':1,'results':{'appid':'123','resolved_category':3},'_playlog_received':100}):
            self.assertEqual(store.deck(123,'cn'),{'id':123,'category':3,'checked':100})
        for payload in ({'appid':124,'resolved_category':3},{'appid':123,'resolved_category':99},{'appid':123,'resolved_category':True},{}):
            with patch.object(store,'fetch',return_value={'success':1,'results':payload}):
                with self.assertRaises(store.Unavailable):store.deck(123,'cn')

    def test_transport_failure_retriable(self):
        with patch.object(store.opener,'open',side_effect=OSError('offline')):
            with self.assertRaises(store.Unavailable):store.players(12)
        self.assertFalse(store.inflight)
        with patch.object(store.opener,'open',return_value=io.BytesIO(b'{"response":{"result":1,"player_count":3}}')):
            self.assertEqual(store.players(12)['players'],3)
    def test_empty_reviews_and_malformed_payload(self):
        empty={'response':{'total_matching':0,'query_summary':{'num_reviews':0,'total_reviews':0,'total_positive':0}}}
        with patch.object(store,'fetch',return_value=empty):
            result=store.reviews(12,'all','0','*','0')
            self.assertEqual((result['entries'],result['cursor'],result['count'],result['positive']),([],None,0,0))
        with patch.object(store,'fetch',return_value={'response':{}}):
            with self.assertRaises(store.Unavailable):store.reviews(12,'all','0','*','0')
    def test_review_deduplication_cursor_and_filters(self):
        valid=dict(recommendationid='123',review='Great',voted_up=True,author={'playtime_at_review':25,'steamid':'private'})
        raw={'response':{'query_summary':{'total_reviews':20,'total_positive':10},'total_matching':2,
                         'reviews':[valid,valid,dict(valid,recommendationid=True),dict(valid,recommendationid='invalid')],'cursor':'abc'}}
        with patch.object(store,'fetch',return_value=raw) as fetch:
            result=store.reviews(12,'schinese','1','abc','0',30)
            self.assertEqual(len(result['entries']),1);self.assertIsNone(result['cursor']);self.assertIsNone(result['count'])
            self.assertNotIn('steamid',json.dumps(result))
            request=json.loads(fetch.call_args.args[1]['input_json'])
            self.assertEqual(request['languages'],['schinese']);self.assertEqual(request['date_range_end']-request['date_range_start'],30*86400)
            self.assertEqual(request['purchase_type'],0)
if __name__=='__main__':unittest.main()
