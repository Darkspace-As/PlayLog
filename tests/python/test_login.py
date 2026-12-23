import unittest,os
from unittest.mock import patch
from urllib.parse import urlsplit,parse_qsl,urlencode
from playlog_core import steam_login as login

@patch.dict(os.environ,PLAYLOG_ORIGIN='https://play.example',STEAM_WEB_KEY='test')
class LoginTests(unittest.TestCase):
    def assertion(self):
        fields=dict(parse_qsl(urlsplit(login.begin()).query))
        fields['state']=dict(parse_qsl(urlsplit(fields['openid.return_to']).query))['state']
        fields['openid.mode']='id_res'
        fields['openid.identity']=fields['openid.claimed_id']='https://steamcommunity.com/openid/id/76561198000000000'
        fields['openid.op_endpoint']=login.OP
        fields['openid.signed']='op_endpoint,identity,claimed_id,response_nonce,return_to,assoc_handle'
        return fields

    def test_replay(self):
        with patch.object(login,'urlopen') as verify,patch.object(login,'steam_profile',return_value=None),patch.object(login,'steam_games',return_value=[dict(title='Test',platform='Steam',minutes=50)]):
            verify.return_value.__enter__.return_value.read.return_value=b'is_valid:true\n'
            query=urlencode(self.assertion())
            self.assertEqual(login.finish(query)['games'][0]['minutes'],50)
            with self.assertRaises(KeyError):login.finish(query)

    def test_wrong_origin(self):
        fields=self.assertion()
        fields['openid.return_to']='https://invalid.example'
        with self.assertRaises(ValueError):login.finish(urlencode(fields))

@patch.dict(os.environ,PLAYLOG_ORIGIN='https://play.example',STEAM_WEB_KEY='test')
class AttemptTests(unittest.TestCase):
    def test_status_scoped_and_replay_safe(self):
        link=login.begin(principal='device-test')
        token=login.token_from_url(link)
        self.assertEqual(login.outcome(token,'device-test'),dict(state='pending'))
        self.assertIsNone(login.outcome(token,'other'))
        fields=dict(parse_qsl(urlsplit(link).query))
        fields.update(state=token)
        fields['openid.mode']='id_res'
        fields['openid.identity']=fields['openid.claimed_id']='https://steamcommunity.com/openid/id/76561198000000000'
        fields['openid.op_endpoint']=login.OP
        fields['openid.signed']='op_endpoint,identity,claimed_id,response_nonce,return_to,assoc_handle'
        with patch.object(login,'urlopen') as verify,patch.object(login,'steam_profile',return_value=None),patch.object(login,'steam_games',return_value=[dict(title='Test',platform='Steam',minutes=50)]):
            verify.return_value.__enter__.return_value.read.return_value=b'is_valid:true\n'
            login.finish(urlencode(fields))
            self.assertEqual(login.outcome(token,'device-test')['state'],'processing')
            login.complete(token,'success',games=1)
            with self.assertRaises(KeyError):login.finish(urlencode(fields))
            login.complete(token,'failed')
            self.assertEqual(login.outcome(token,'device-test'),dict(state='success',games=1))
    def test_failed_attempt(self):
        link=login.begin(principal='device-test')
        token=login.token_from_url(link)
        with self.assertRaises(ValueError):
            login.finish(urlencode(dict(state=token,**{'openid.return_to':'wrong'})))
        self.assertEqual(login.outcome(token,'device-test'),dict(state='failed'))
