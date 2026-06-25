USE NS mkb DB mkb;
-- Dimension must match your embedding model. nomic-embed-text (Ollama) = 768.
-- Drop this file (and the <|k|> query) if you skip embeddings entirely.
DEFINE INDEX note_vec ON note FIELDS embedding HNSW DIMENSION 768 DIST COSINE;
