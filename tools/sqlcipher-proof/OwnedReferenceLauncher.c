/* Standalone public-fixture runner; never reads app data or accepts keys. */
int docsafe_generated_index_probe(const char *directory);
int main(int argc, char **argv) {
  if (argc != 2) return 2;
  return docsafe_generated_index_probe(argv[1]);
}
