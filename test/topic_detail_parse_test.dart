import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:flutter_v2ex/http/init.dart';
import 'package:flutter_v2ex/http/topic.dart';
import 'package:flutter_v2ex/utils/storage.dart';

/// Structurally copied from the 2026-12 V2EX reply markup: the floor moved to
/// `span.no` inside a flex row and the thanks count carries extra classes.
String topicHtml({
  String replyCount = '178 replies',
  int floor = 7,
  bool loggedIn = false,
}) =>
    '''
<html><body>
<div id="Wrapper"><div class="content">
  <div class="box">
    <div class="header"><div class="fr"><a href="/member/alice">
      <img src="//cdn.v2ex.com/avatar/alice.png" class="avatar"></a></div>
      <a href="/">V2EX</a> <span class="chevron">&nbsp;›&nbsp;</span>
      <a href="/go/flutter">Flutter</a>
      <div class="sep"></div>
      <h1>页面标题</h1>
      <small class="gray">By <a href="/member/alice">alice</a> at 3 天前 · 1234 次点击</small>
    </div>
    <div class="cell"><div class="topic_content">主题正文</div></div>
    ${loggedIn ? '''
    <div class="inner"><div class="fr" align="right">
      <span style="font-size: 10px; color: #99a;">7 人收藏 &nbsp; </span>
      <a href="/unfavorite/topic/1?once=1" class="op">取消收藏</a>
      <div id="topic_thank"><span class="topic_thanked">感谢已发送</span></div>
    </div></div>''' : ''}
  </div>
  <div class="sep"></div>
  <div class="box reply-threads">
    <div class="cell"><span class="gray">$replyCount</span></div>
    <div class="cell"><span class="page_current">1</span>
      <a href="/t/1?p=2" class="page_normal">2</a></div>
    <div id="r_9" class="cell" data-reply-id="9">
      <table><tr>
        <td><img src="//cdn.v2ex.com/avatar/bob.png" class="avatar"></td>
        <td></td>
        <td>
          <div class="flex-one-row gap10">
            <div class="flex-one-row gap10"><strong><a href="/member/bob">bob</a></strong>
              <div class="badges"><div class="badge mod">MOD</div><div class="badge op">OP</div></div>
              <span class="fade small">3 天前 via iPhone</span>
              <span class="small fade flex-one-row gap5">
                <img src="/static/img/heart.png" alt="❤️" >2</span>
            </div>
            <div class="flex-one-row gap10">
              ${loggedIn ? '<div id="thank_area_9" class="thank_area thanked">感谢已发送</div>' : ''}
              <span class="no">$floor</span></div>
          </div>
          <div class="sep"></div>
          <div class="reply_content">回复内容</div>
        </td>
      </tr></table>
    </div>
    <div id="r_10" class="cell" data-reply-id="10">
      <table><tr>
        <td><img src="//cdn.v2ex.com/avatar/carol.png" class="avatar"></td>
        <td></td>
        <td>
          <div class="flex-one-row gap10">
            <div class="flex-one-row gap10"><strong><a href="/member/carol">carol</a></strong>
              <div class="badges"></div>
              <span class="fade small">2 天前</span>
            </div>
            <div class="flex-one-row gap10"><span class="no">${floor + 1}</span></div>
          </div>
          <div class="reply_content">第二条</div>
        </td>
      </tr></table>
    </div>
  </div>
</div></div>
</body></html>
''';

class HtmlAdapter implements HttpClientAdapter {
  String html = '';
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    return ResponseBody.fromString(html, 200, headers: {
      Headers.contentTypeHeader: ['text/html; charset=utf-8']
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  final adapter = HtmlAdapter();

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('vvex_topic_detail');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => directory.path);
    await GetStorage('GetStorage', directory.path).initStorage;
    await GStorage().setLoginStatus(false);
    await GStorage().setUserInfo({});
    Request();
    await Request().setCookie();
    Request.dio.interceptors.clear();
    Request.dio.httpClientAdapter = adapter;
  });

  tearDownAll(() async {
    Request.dio.close(force: true);
    try {
      await directory.delete(recursive: true);
    } on FileSystemException {
      if (!Platform.isWindows) rethrow;
    }
  });

  test('parses the current reply markup', () async {
    adapter.html = topicHtml();
    final model = await TopicWebApi.getTopicDetail('1', 1, silent: true);

    expect(model.topicTitle, '页面标题');
    expect(model.nodeId, 'flutter');
    expect(model.nodeName, 'Flutter');
    expect(model.content, '主题正文');
    expect(model.replyCount, 178);
    expect(model.totalPage, 2);
    expect(model.replyList, hasLength(2));

    final first = model.replyList.first;
    expect(first.replyId, '9');
    expect(first.userName, 'bob');
    expect(first.floorNumber, 7);
    expect(first.favorites, 2);
    expect(first.isMod, isTrue);
    expect(first.isOwner, isTrue);
    expect(first.lastReplyTime.trim(), '3 天前');
    expect(first.platform, 'iPhone');
    expect(first.content, '回复内容');
    expect(first.avatar, '//cdn.v2ex.com/avatar/bob.png');

    final second = model.replyList.last;
    expect(second.floorNumber, 8);
    expect(second.favorites, 0);
    expect(second.isMod, isFalse);
    expect(second.isOwner, isFalse);
    expect(second.platform, '');
  });

  test('parses favorite and thanked state while logged in', () async {
    adapter.html = topicHtml(loggedIn: true);
    final model = await TopicWebApi.getTopicDetail('1', 1, silent: true);

    expect(model.isFavorite, isTrue);
    expect(model.favoriteCount, 7);
    expect(model.isThank, isTrue);
    expect(model.replyList.first.favoritesStatus, isTrue);
    expect(model.replyList.last.favoritesStatus, isFalse);
  });

  for (final entry in {
    '178 replies': 178,
    '42 条回复': 42,
    '1 reply': 1,
  }.entries) {
    test('parses the reply count "${entry.key}"', () async {
      adapter.html = topicHtml(replyCount: entry.key, floor: 101);
      final model = await TopicWebApi.getTopicDetail('1', 2, silent: true);

      expect(model.replyCount, entry.value);
      expect(model.replyList.first.floorNumber, 101);
    });
  }
}
