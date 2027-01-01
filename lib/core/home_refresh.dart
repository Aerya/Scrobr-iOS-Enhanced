/// Rule shared by Home's shows and movies refresh: an error keeps the rows
/// that were already shown and cached; a successful answer, even an empty
/// one, replaces them.
List<Map<String, dynamic>> rowsOnRefresh({
  required List<Map<String, dynamic>> previous,
  required List<Map<String, dynamic>> fresh,
  required bool failed,
}) => failed ? previous : fresh;
