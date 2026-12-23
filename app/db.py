from dotenv import load_dotenv
import psycopg2
from psycopg2.extras import RealDictCursor
from contextlib import contextmanager

load_dotenv()

@contextmanager
def get_connection():
     conn = psycopg2.connect(cursor_factory=RealDictCursor)
     try:
         yield conn
         conn.commit()
     except Exception:
         if not conn.closed:
             conn.rollback()
         raise
     finally:
         if not conn.closed:
            conn.close()