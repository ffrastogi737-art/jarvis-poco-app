import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../engine/outfit_engine.dart';
import '../theme.dart';
import 'common.dart';

/// Clean flat-lay collage of an outfit (also the no-API "try-on" and the share image).
class FlatLay extends StatelessWidget {
  final Outfit outfit;
  final GlobalKey? boundary;
  const FlatLay(this.outfit, {super.key, this.boundary});
  @override
  Widget build(BuildContext context) => RepaintBoundary(
        key: boundary,
        child: Container(
          padding: const EdgeInsets.all(16), color: C.bg,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('StyleVault', style: heading(18, color: C.primary)),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [
              for (final i in outfit.items) Column(children: [
                ItemTile(i, size: 84), const SizedBox(height: 4),
                SizedBox(width: 84, child: Text(i.name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: C.grey))),
              ]),
            ]),
          ]),
        ),
      );
}

/// Renders the collage to a PNG and opens the share sheet.
Future<void> shareFlatLay(GlobalKey key) async {
  final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
  final img = await b.toImage(pixelRatio: 3);
  final png = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  final f = File('${(await getTemporaryDirectory()).path}/look_${DateTime.now().millisecondsSinceEpoch}.png')..writeAsBytesSync(png);
  await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], text: 'My look from StyleVault'));
}
