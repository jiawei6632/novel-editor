import 'package:sembast/sembast_io.dart';
import 'package:path_provider/path_provider.dart';

Future<Database> openLibrary(String name) async => databaseFactoryIo
    .openDatabase('${(await getApplicationSupportDirectory()).path}/$name.db');
