import 'package:tz_matrix/tz_matrix.dart';

void main() {
  print(parseOptions(['--zones', 'UTC,Europe/Paris']).zones);
}
