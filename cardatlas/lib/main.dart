import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_svg/flutter_svg.dart';

const kDisclaimer = '本应用仅收集整理公开的礼品卡销售渠道信息供参考，不销售、不代购、不推荐任何商家，不对交易结果负责。购买前请自行核实商家资质与卡种，谨防黑卡与诈骗，低价离谱的渠道请勿购买。';
const kBlackCard = '⚠️ 黑卡警告：正规渠道基本原价或溢价，长期 7 折以下极大概率是盗刷黑卡，拒付后 Apple 可封兑换账号。';

class Region {
  final String code, name, flag, note;
  Region(this.code, this.name, this.flag, this.note);
  factory Region.fromJson(Map j) => Region(j['code'], j['name'], j['flag'], j['note'] ?? '');
}

class Channel {
  final String id, name, tier, url, payment, denominations, price, reputation, risk, note, kind;
  final List<String> regions;
  final Map<String, String> regionDenominations;
  Channel(Map j)
      : id = j['id'], name = j['name'], tier = j['tier'], url = j['url'] ?? '',
        payment = j['payment'] ?? '', denominations = j['denominations'] ?? '',
        price = j['price'] ?? '', reputation = j['reputation'] ?? '',
        risk = j['risk'] ?? '', note = j['note'] ?? '', kind = j['kind'] ?? 'seller',
        regions = List<String>.from(j['regions'] ?? []),
        regionDenominations = Map<String, String>.from(j['regionDenominations'] ?? {});
  bool get isSeller => kind == 'seller';
  String denominationsFor(String? regionCode) {
    if (regionCode != null && regionDenominations.containsKey(regionCode)) {
      return regionDenominations[regionCode]!;
    }
    if (regions.length <= 1) return denominations;
    return '该区面额以站内为准（全区面额见详情）';
  }
}

class Deal {
  final String title, region, desc, note;
  Deal(Map j) : title = j['title'], region = j['region'], desc = j['desc'], note = j['note'] ?? '';
}

class CustomSite {
  String id, name, url, region, note;
  CustomSite(this.id, this.name, this.url, this.region, this.note);
  Map toJson() => {'id': id, 'name': name, 'url': url, 'region': region, 'note': note};
  factory CustomSite.fromJson(Map j) => CustomSite(j['id'], j['name'] ?? '', j['url'] ?? '', j['region'] ?? 'GLOBAL', j['note'] ?? '');
  Channel toChannel() => Channel({
        'id': id, 'name': name, 'tier': 'C', 'kind': 'custom',
        'regions': [region], 'url': url, 'note': note,
        'risk': '用户自加，未经核实，请自行判断商家可靠性',
      });
}

const kRemoteDataUrl =
    'https://raw.githubusercontent.com/Blacklany/OmniVerse/main/cardatlas/data.json';

class Store {
  static String date = '';
  static String dataSource = '内置数据';
  static List<Region> regions = [];
  static List<Channel> channels = [];
  static List<Deal> deals = [];
  static Set<String> favs = {};
  static List<String> recent = [];
  static List<CustomSite> customSites = [];
  static Set<String> hidden = {};
  static Region? region(String code) {
    for (final r in regions) { if (r.code == code) return r; }
    return null;
  }
  static bool _valid(Map j) =>
      j['channels'] is List &&
      (j['channels'] as List).length > 50 &&
      j['regions'] is List &&
      j['deals'] is List;

  static Future<String?> _fetchRemote() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(kRemoteDataUrl));
      final resp = await req.close().timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return null;
      return await resp.transform(utf8.decoder).join();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    Map? j;
    // 1) 远程数据（改数据只推 JSON 不用发版）
    final remote = await _fetchRemote();
    if (remote != null) {
      try {
        final parsed = jsonDecode(remote) as Map;
        if (_valid(parsed)) {
          j = parsed;
          dataSource = '远程数据';
          await prefs.setString('cached_data_json', remote);
        }
      } catch (_) {}
    }
    // 2) 本地缓存 3) 内置数据
    if (j == null) {
      final cached = prefs.getString('cached_data_json');
      if (cached != null) {
        try {
          final parsed = jsonDecode(cached) as Map;
          if (_valid(parsed)) {
            j = parsed;
            dataSource = '本地缓存';
          }
        } catch (_) {}
      }
    }
    if (j == null) {
      j = jsonDecode(await rootBundle.loadString('assets/data.json')) as Map;
      dataSource = '内置数据';
    }
    date = j['date'] ?? '';
    regions = (j['regions'] as List).map((e) => Region.fromJson(e)).toList();
    channels = (j['channels'] as List).map((e) => Channel(e)).toList();
    deals = (j['deals'] as List).map((e) => Deal(e)).toList();
    final p = await SharedPreferences.getInstance();
    favs = (p.getStringList('favs') ?? []).toSet();
    recent = p.getStringList('recent') ?? [];
    hidden = (p.getStringList('hidden_channels') ?? []).toSet();
    try {
      customSites = ((jsonDecode(p.getString('custom_sites') ?? '[]')) as List)
          .map((e) => CustomSite.fromJson(e as Map)).toList();
    } catch (_) { customSites = []; }
  }
  static Future<void> saveHidden() async =>
      (await SharedPreferences.getInstance()).setStringList('hidden_channels', hidden.toList());
  static List<Channel> get visibleChannels =>
      channels.where((c) => !hidden.contains(c.id)).toList();
  static Future<void> saveCustom() async =>
      (await SharedPreferences.getInstance()).setString(
          'custom_sites', jsonEncode(customSites.map((e) => e.toJson()).toList()));
  static Future<void> saveRecent() async =>
      (await SharedPreferences.getInstance()).setStringList('recent', recent);
  static Future<void> saveFavs() async =>
      (await SharedPreferences.getInstance()).setStringList('favs', favs.toList());
  static Future<void> pushRecent(String id) async {
    recent.remove(id); recent.insert(0, id);
    if (recent.length > 20) recent = recent.sublist(0, 20);
    (await SharedPreferences.getInstance()).setStringList('recent', recent);
  }
}

void main() => runApp(const App());

/// 内置旗帜 SVG（flag-icons, MIT），离线可用，不依赖旗帜 emoji 字体。
class FlagIcon extends StatelessWidget {
  final String code;
  final double width;
  const FlagIcon(this.code, {super.key, this.width = 44});
  @override
  Widget build(BuildContext context) {
    final file = code.toLowerCase();
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SvgPicture.asset('assets/flags/$file.svg',
          width: width, height: width * 0.75, fit: BoxFit.cover),
    );
  }
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'CardAtlas',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true, colorSchemeSeed: const Color(0xFF0A84FF), brightness: Brightness.dark),
        home: const Home(),
      );
}

Color tierColor(String t) => t == 'A' ? Colors.green : (t == 'B' ? Colors.orange : Colors.red);
String tierLabel(String t) => t == 'A' ? 'A 官方/授权' : (t == 'B' ? 'B 老牌转售' : '待核实');
String kindLabel(Channel c) => switch (c.kind) {
      'comparison' => '比价导流 · 不卖卡',
      'warning' => '⚠️ 该区无卡警告',
      'b2b' => 'B2B 批发 · 消费者不能买',
      'unverified' => '售卖区未核实',
      'custom' => '我的自定义 · 未经核实',
      _ => tierLabel(c.tier),
    };
Color kindColor(Channel c) => c.isSeller ? tierColor(c.tier) : Colors.blueGrey;

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;
  bool ready = false;
  String query = '';
  final TextEditingController searchCtl = TextEditingController();
  @override
  void initState() {
    super.initState();
    Store.load().then((_) => setState(() => ready = true));
  }

  List<Channel> search() {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return [];
    return Store.visibleChannels.where((c) =>
        c.name.toLowerCase().contains(q) ||
        c.payment.toLowerCase().contains(q) ||
        c.regions.any((r) => (Store.region(r)?.name ?? '').contains(query.trim()))).toList();
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final pages = [_regionsPage(), _dealsPage(), _favPage(), _aboutPage()];
    return Scaffold(
      appBar: AppBar(title: Text(['CardAtlas 渠道目录', '优惠活动', '收藏 / 最近', '关于'][tab])),
      body: pages[tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.public), label: '地区'),
          NavigationDestination(icon: Icon(Icons.local_offer), label: '优惠'),
          NavigationDestination(icon: Icon(Icons.star), label: '收藏'),
          NavigationDestination(icon: Icon(Icons.info_outline), label: '关于'),
        ],
      ),
    );
  }

  Widget _banner() => Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.red.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.red.withValues(alpha: 0.5))),
        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(kBlackCard, style: TextStyle(fontWeight: FontWeight.bold, color: Colors.redAccent)),
          SizedBox(height: 6),
          Text(kDisclaimer, style: TextStyle(fontSize: 12)),
        ]),
      );

  Widget _regionsPage() {
    final results = search();
    return ListView(children: [
      _banner(),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: SearchBar(
          controller: searchCtl,
          hintText: '搜索站名 / 地区 / 支付方式（如 支付宝）',
          leading: const Icon(Icons.search),
          trailing: [
            if (query.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.clear),
                tooltip: '清除搜索',
                onPressed: () => setState(() {
                  query = '';
                  searchCtl.clear();
                }),
              ),
          ],
          onChanged: (v) => setState(() => query = v),
        ),
      ),
      if (query.trim().isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(children: [
            Expanded(child: Text('搜索结果 ${results.length} 条')),
            TextButton.icon(
              icon: const Icon(Icons.arrow_back, size: 18),
              label: const Text('取消搜索'),
              onPressed: () => setState(() {
                query = '';
                searchCtl.clear();
              }),
            ),
          ]),
        ),
        ...results.map((c) => ChannelTile(c, onChanged: () => setState(() {}))),
      ] else
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.95),
          itemCount: Store.regions.length,
          itemBuilder: (_, i) {
            final r = Store.regions[i];
            final n = Store.visibleChannels.where((c) => c.isSeller && c.regions.contains(r.code)).length;
            return InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RegionPage(r))).then((_) => setState(() {})),
              child: Container(
                decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(14)),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  FlagIcon(r.code, width: 52),
                  const SizedBox(height: 6),
                  Text(r.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('$n 个渠道', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                ]),
              ),
            );
          },
        ),
      const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text('比价导流（不卖卡，仅比价参考）', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.blueGrey))),
      ...Store.visibleChannels.where((c) => c.kind == 'comparison').map((c) => ChannelTile(c, onChanged: () => setState(() {}))),
      Padding(padding: const EdgeInsets.all(12), child: Text('数据更新日期：${Store.date}（${Store.dataSource}）· 共 ${Store.channels.length} 个渠道 · 价格库存随时变，以站内结算页为准', style: const TextStyle(fontSize: 12, color: Colors.grey))),
    ]);
  }

  Widget _dealsPage() => ListView(children: [
        _banner(),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text('活动信息为收集整理，时效与规则以商家页面为准，过期活动不另行通知。',
              style: TextStyle(fontSize: 12, color: Colors.grey)),
        ),
        ...Store.deals.map((d) => Card(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: ListTile(
                leading: FlagIcon(d.region, width: 40),
                title: Text(d.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('${d.desc}\n${d.note}'),
                isThreeLine: true,
              ),
            )),
      ]);

  Widget _favPage() {
    final favs = Store.channels.where((c) => Store.favs.contains(c.id)).toList();
    final recents = Store.recent.map((id) => Store.channels.where((c) => c.id == id).firstOrNull).whereType<Channel>().toList();
    return ListView(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Row(children: [
          const Expanded(child: Text('我的自定义站点', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
          FilledButton.icon(
            icon: const Icon(Icons.add, size: 18),
            label: const Text('添加站点'),
            onPressed: () => showCustomSiteEditor(context, null, () => setState(() {})),
          ),
        ]),
      ),
      if (Store.customSites.isEmpty)
        const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('还没有自定义站点，点右上角添加你常用的站（用户自加、未经核实）')),
      ...Store.customSites.map((site) => CustomSiteTile(site, onChanged: () => setState(() {}))),
      const Padding(padding: EdgeInsets.all(12), child: Text('我的收藏', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
      if (favs.isEmpty) const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('还没有收藏，点渠道右侧星标添加')),
      ...favs.map((c) => ChannelTile(c, onChanged: () => setState(() {}))),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Row(children: [
          const Expanded(child: Text('最近浏览', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
          if (recents.isNotEmpty)
            TextButton.icon(
              icon: const Icon(Icons.delete_sweep, size: 18),
              label: const Text('全部清除'),
              onPressed: () async {
                Store.recent = [];
                await Store.saveRecent();
                setState(() {});
              },
            ),
        ]),
      ),
      if (recents.isEmpty) const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('暂无记录')),
      ...recents.map((c) => ChannelTile(c,
            onChanged: () => setState(() {}),
            onDelete: () async {
              Store.recent.remove(c.id);
              await Store.saveRecent();
              setState(() {});
            },
          )),
    ]);
  }

  Widget _aboutPage() => ListView(padding: const EdgeInsets.all(16), children: [
        const Text('CardAtlas v1.0.1', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Text('收录 ${Store.channels.length} 个渠道、${Store.regions.length} 个地区。数据更新日期：${Store.date}（${Store.dataSource}）。'),
        const SizedBox(height: 16),
        const Text('免责声明', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text(kDisclaimer),
        const SizedBox(height: 12),
        const Text(kBlackCard),
        const SizedBox(height: 16),
        if (Store.hidden.isNotEmpty) ...[
          Text('已隐藏 ${Store.hidden.length} 个渠道', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.restore, size: 18),
            label: const Text('恢复全部隐藏渠道'),
            onPressed: () async {
              Store.hidden = {};
              await Store.saveHidden();
              setState(() {});
            },
          ),
          const SizedBox(height: 16),
        ],
        const Text('分级说明', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('A 档：官方/授权零售，原价。\nB 档：老牌转售，溢价，小额谨慎。\n待核实：有疑点或投诉，默认折叠，不推荐直接下单。\n\n分级仅为信息整理，不构成推荐。'),
        const SizedBox(height: 16),
        const Text('下单前检查', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('1. 卡区与 Apple 账户区一致（欧元各国不互通）\n2. 分清统一卡 / App Store 卡 / 硬件卡\n3. 先小额试单，到码立刻兑换\n4. 保留订单邮件与支付截图\n5. 码不要发给任何自称客服的人'),
      ]);
}

Future<void> hideChannel(BuildContext context, Channel c, VoidCallback onChanged) async {
  Store.hidden.add(c.id);
  await Store.saveHidden();
  onChanged();
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('已隐藏「${c.name}」，可在关于页恢复全部'),
      action: SnackBarAction(
        label: '撤销',
        onPressed: () async {
          Store.hidden.remove(c.id);
          await Store.saveHidden();
          onChanged();
        },
      ),
    ));
  }
}

void showReportError(BuildContext context, Channel c) {
  final text = '【CardAtlas 渠道信息错误报告】\n'
      '渠道：${c.name}\n'
      '地区：${c.regions.join(', ')}\n'
      '网址：${c.url}\n'
      '数据日期：${Store.date}（${Store.dataSource}）\n'
      '问题描述：（请填写，如链接打不开/地区不对/面额错误）';
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('报告错误'),
      content: SelectableText(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
        FilledButton.icon(
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('复制报告文本'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: text));
            if (ctx.mounted) {
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已复制，可粘贴分享给维护者')));
            }
          },
        ),
      ],
    ),
  );
}

class ChannelTile extends StatelessWidget {
  final Channel c;
  final VoidCallback onChanged;
  final String? regionCode;
  final VoidCallback? onDelete;
  const ChannelTile(this.c, {super.key, required this.onChanged, this.regionCode, this.onDelete});
  @override
  Widget build(BuildContext context) {
    final fav = Store.favs.contains(c.id);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: ListTile(
        title: Row(children: [
          Expanded(child: Text(c.name, style: const TextStyle(fontWeight: FontWeight.bold))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: kindColor(c).withValues(alpha: 0.2), borderRadius: BorderRadius.circular(8)),
            child: Text(kindLabel(c), style: TextStyle(fontSize: 11, color: kindColor(c))),
          ),
        ]),
        subtitle: Text([
          if (c.payment.isNotEmpty) '支付：${c.payment}',
          if (c.denominationsFor(regionCode).isNotEmpty) '面额：${c.denominationsFor(regionCode)}',
          if (c.price.isNotEmpty) '价格：${c.price}',
          if (c.risk.isNotEmpty) '风险：${c.risk}',
        ].join('\n'), maxLines: 4, overflow: TextOverflow.ellipsis),
        isThreeLine: true,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (onDelete != null)
            IconButton(icon: const Icon(Icons.close, size: 20), tooltip: '删除这条记录', onPressed: onDelete),
          IconButton(
          icon: Icon(fav ? Icons.star : Icons.star_border, color: fav ? Colors.amber : null),
          onPressed: () async {
            fav ? Store.favs.remove(c.id) : Store.favs.add(c.id);
            await Store.saveFavs();
            onChanged();
          },
          ),
        ]),
        onLongPress: () => showModalBottomSheet(
          context: context,
          builder: (ctx) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                leading: const Icon(Icons.visibility_off),
                title: const Text('隐藏此渠道'),
                subtitle: const Text('本地隐藏，可在关于页恢复全部'),
                onTap: () {
                  Navigator.pop(ctx);
                  hideChannel(context, c, onChanged);
                },
              ),
              ListTile(
                leading: const Icon(Icons.report_outlined),
                title: const Text('报告错误'),
                onTap: () {
                  Navigator.pop(ctx);
                  showReportError(context, c);
                },
              ),
            ]),
          ),
        ),
        onTap: () async {
          await Store.pushRecent(c.id);
          if (context.mounted) {
            Navigator.push(context, MaterialPageRoute(builder: (_) => DetailPage(c))).then((_) => onChanged());
          }
        },
      ),
    );
  }
}

class RegionPage extends StatefulWidget {
  final Region region;
  const RegionPage(this.region, {super.key});
  @override
  State<RegionPage> createState() => _RegionPageState();
}

class _RegionPageState extends State<RegionPage> {
  @override
  Widget build(BuildContext context) {
    final list = Store.visibleChannels.where((c) => c.regions.contains(widget.region.code)).toList();
    final sellers = list.where((c) => c.isSeller).toList();
    final warnings = list.where((c) => !c.isSeller).toList();
    List<Channel> byTier(String t) => sellers.where((c) => c.tier == t).toList();
    return Scaffold(
      appBar: AppBar(title: Row(mainAxisSize: MainAxisSize.min, children: [FlagIcon(widget.region.code, width: 34), const SizedBox(width: 10), Text(widget.region.name)])),
      body: ListView(children: [
        Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.amber.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
          child: Text('地区注意事项：${widget.region.note}'),
        ),
        for (final t in ['A', 'B'])
          if (byTier(t).isNotEmpty) ...[
            Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: Text(tierLabel(t), style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: tierColor(t)))),
            ...byTier(t).map((c) => ChannelTile(c, regionCode: widget.region.code, onChanged: () => setState(() {}))),
          ],
        if (byTier('C').isNotEmpty)
          ExpansionTile(
            title: Text('待核实 / 不推荐（${byTier('C').length}，默认折叠）', style: const TextStyle(color: Colors.redAccent)),
            children: byTier('C').map((c) => ChannelTile(c, regionCode: widget.region.code, onChanged: () => setState(() {}))).toList(),
          ),
        if (Store.customSites.where((e) => e.region == widget.region.code).isNotEmpty) ...[
          const Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 4), child: Text('我的自定义（未经核实）', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.purpleAccent))),
          ...Store.customSites.where((e) => e.region == widget.region.code)
              .map((site) => CustomSiteTile(site, onChanged: () => setState(() {}))),
        ],
        if (warnings.isNotEmpty) ...[
          const Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 4), child: Text('⚠️ 该区无卡 / 非售卖条目', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.blueGrey))),
          ...warnings.map((c) => ChannelTile(c, regionCode: widget.region.code, onChanged: () => setState(() {}))),
        ],
        if (sellers.isEmpty && warnings.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('该地区暂无收录渠道')),
      ]),
    );
  }
}

class DetailPage extends StatefulWidget {
  final Channel c;
  const DetailPage(this.c, {super.key});
  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  Widget row(String k, String v) => v.isEmpty
      ? const SizedBox.shrink()
      : Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(k, style: const TextStyle(color: Colors.grey, fontSize: 13)),
          const SizedBox(height: 2),
          SelectableText(v),
        ]));

  Future<void> open() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('跳转前提示'),
        content: const Text('$kDisclaimer\n\n$kBlackCard'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('我知道了，继续')),
        ],
      ),
    );
    if (ok == true && widget.c.url.isNotEmpty) {
      await launchUrl(Uri.parse(widget.c.url), mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final fav = Store.favs.contains(c.id);
    return Scaffold(
      appBar: AppBar(title: const Text('渠道详情'), actions: [
        IconButton(
          icon: Icon(fav ? Icons.star : Icons.star_border, color: fav ? Colors.amber : null),
          onPressed: () async {
            fav ? Store.favs.remove(c.id) : Store.favs.add(c.id);
            await Store.saveFavs();
            setState(() {});
          },
        ),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(c.name, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          Chip(label: Text(kindLabel(c)), backgroundColor: kindColor(c).withValues(alpha: 0.2)),
          ...c.regions.map((r) => Chip(avatar: FlagIcon(r, width: 22), label: Text(Store.region(r)?.name ?? r))),
        ]),
        const SizedBox(height: 12),
        row('网址', c.url),
        row('支付方式', c.payment),
        row('面额', c.denominations),
        row('溢价 / 折扣', c.price),
        row('口碑', c.reputation),
        row('风险提示', c.risk),
        if (c.note.isNotEmpty) ExpansionTile(title: const Text('调研原文摘录'), children: [Padding(padding: const EdgeInsets.all(12), child: SelectableText(c.note))]),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: c.url.isEmpty ? null : open,
          icon: const Icon(Icons.open_in_browser),
          label: Text(c.url.isEmpty ? '无直达链接（线下/App 内）' : '前往该渠道（外开浏览器）'),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.report_outlined, size: 18),
              label: const Text('报告错误'),
              onPressed: () => showReportError(context, c),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.visibility_off, size: 18),
              label: const Text('隐藏此渠道'),
              onPressed: () async {
                await hideChannel(context, c, () {});
                if (context.mounted) Navigator.pop(context);
              },
            ),
          ),
        ]),
        const SizedBox(height: 12),
        const Text(kDisclaimer, style: TextStyle(fontSize: 12, color: Colors.grey)),
      ]),
    );
  }
}


class CustomSiteTile extends StatelessWidget {
  final CustomSite site;
  final VoidCallback onChanged;
  const CustomSiteTile(this.site, {super.key, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    final r = Store.region(site.region);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: ListTile(
        title: Row(children: [
          Expanded(child: Text(site.name, style: const TextStyle(fontWeight: FontWeight.bold))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: Colors.purpleAccent.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(8)),
            child: const Text('我的自定义 · 未经核实', style: TextStyle(fontSize: 11, color: Colors.purpleAccent)),
          ),
        ]),
        subtitle: Text([
          '${r?.name ?? site.region}',
          if (site.url.isNotEmpty) site.url,
          if (site.note.isNotEmpty) site.note,
        ].join('\n'), maxLines: 3, overflow: TextOverflow.ellipsis),
        trailing: PopupMenuButton<String>(
          onSelected: (v) async {
            if (v == 'edit') {
              showCustomSiteEditor(context, site, onChanged);
            } else if (v == 'delete') {
              Store.customSites.removeWhere((e) => e.id == site.id);
              await Store.saveCustom();
              onChanged();
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'edit', child: Text('编辑')),
            PopupMenuItem(value: 'delete', child: Text('删除')),
          ],
        ),
        onTap: () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => DetailPage(site.toChannel()))).then((_) => onChanged()),
      ),
    );
  }
}

void showCustomSiteEditor(BuildContext context, CustomSite? existing, VoidCallback onChanged) {
  final nameCtl = TextEditingController(text: existing?.name ?? '');
  final urlCtl = TextEditingController(text: existing?.url ?? '');
  final noteCtl = TextEditingController(text: existing?.note ?? '');
  String region = existing?.region ?? 'US';
  showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: Text(existing == null ? '添加自定义站点' : '编辑站点'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: nameCtl, decoration: const InputDecoration(labelText: '名称 *')),
            TextField(controller: urlCtl, decoration: const InputDecoration(labelText: '网址（https://…）'), keyboardType: TextInputType.url),
            DropdownButtonFormField<String>(
              initialValue: region,
              decoration: const InputDecoration(labelText: '地区'),
              items: Store.regions
                  .map((r) => DropdownMenuItem(value: r.code, child: Row(children: [FlagIcon(r.code, width: 26), const SizedBox(width: 8), Text(r.name)])))
                  .toList(),
              onChanged: (v) => setLocal(() => region = v ?? 'US'),
            ),
            TextField(controller: noteCtl, decoration: const InputDecoration(labelText: '备注')),
            const SizedBox(height: 8),
            const Text('用户自加站点未经核实，跳转前同样会弹免责提示。',
                style: TextStyle(fontSize: 12, color: Colors.grey)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () async {
              final name = nameCtl.text.trim();
              if (name.isEmpty) return;
              var url = urlCtl.text.trim();
              if (url.isNotEmpty && !url.contains('://')) url = 'https://$url';
              if (existing == null) {
                Store.customSites.add(CustomSite(
                    'custom-${DateTime.now().millisecondsSinceEpoch}',
                    name, url, region, noteCtl.text.trim()));
              } else {
                existing
                  ..name = name
                  ..url = url
                  ..region = region
                  ..note = noteCtl.text.trim();
              }
              await Store.saveCustom();
              if (ctx.mounted) Navigator.pop(ctx);
              onChanged();
            },
            child: const Text('保存'),
          ),
        ],
      ),
    ),
  );
}
