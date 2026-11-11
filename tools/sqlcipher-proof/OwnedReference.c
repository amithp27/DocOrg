/* Sole exported C function for generated source/linkage experiments only.
 * Not a Java/native handle API: the reference may exit this disposable process
 * on failure. Never load this test entry in the application UI process. */
int docsafe_reference_main(int argc, char **argv);
int docsafe_generated_index_probe(const char *directory) {
  char name[] = "DocSafe-public-reference";
  char *arguments[] = {name, (char *)directory};
  return docsafe_reference_main(2, arguments);
}
