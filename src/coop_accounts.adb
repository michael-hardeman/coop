with Sparrow.Crypto;
with Sparrow.Sqlite; use Sparrow.Sqlite;
with Coop_Settings;

package body Coop_Accounts is

   STEPS : constant Sparrow.Sqlite.Step_List :=
      (1 => Sparrow.Sqlite.Step (1, "CREATE TABLE IF NOT EXISTS accounts ("
                                    & "  id         INTEGER PRIMARY KEY,"
                                    & "  name       TEXT NOT NULL UNIQUE COLLATE NOCASE,"
                                    & "  password   TEXT NOT NULL,"
                                    & "  stamp      INTEGER NOT NULL DEFAULT 1,"
                                    & "  created    INTEGER NOT NULL DEFAULT (unixepoch()),"
                                    & "  last_login INTEGER)"));

   DATABASE_PATH : constant Str := Coop_Settings.Database_File;

   package Databases is new Sparrow.Sqlite.Per_Worker (Worker_Id, Path => DATABASE_PATH, Steps => STEPS);

   procedure Open_Connection  (Worker : Worker_Id) renames Databases.Open;
   procedure Close_Connection (Worker : Worker_Id) renames Databases.Close;

   ACCOUNT_NAME : constant Str := "COOP_ACCOUNT";
   NEW_PASSWORD : constant Str := "COOP_ACCOUNT_PASSWORD";
   REMOVE       : constant Str := "COOP_ACCOUNT_REMOVE";

   function New_Hash (Password : Str) return Str is
      Salt : Sparrow.Crypto.Salt_Bytes;
      begin
         Sparrow.Crypto.Fill_Random (Salt);
         return Sparrow.Crypto.Hash_Password (Password, Salt);
      end;

   DECOY_HASH : constant Str := New_Hash ("not anyone's password");

   function Valid_Name (Name : Str) return Boolean
      is (Name'Length in 1..32 and then (for all Symbol of Name => Symbol in 'a'..'z' | 'A'..'Z' | '0'..'9' | '_' | '-'));

   function Any_Accounts (Worker : Worker_Id) return Boolean is
      Count : Statement;
      begin
         Prepare (Databases.Connection (Worker), Count, "SELECT count(*) FROM accounts");
         return Next_Row (Count) and then Integer_Value (Count, 1) > 0;
      end;

   function Stamp_Of (Worker : Worker_Id; Id : Long) return Natural is
      Find : Statement;
      begin
         Prepare (Databases.Connection (Worker), Find, "SELECT stamp FROM accounts WHERE id = ?1");
         Bind (Find, 1, Id);
         return (if Next_Row (Find) then Natural (Integer_Value (Find, 1)) else 0);
      end;

   procedure Check (Worker   : Worker_Id;
                    Name     : Str_UTF8;
                    Password : Str;
                    Id       : in out Long;
                    Stamp    : in out Natural;
                    Found    : in out Str_Unbound) is
      Find  : Statement;
      Touch : Statement;
      begin
         Id := 0;
         Prepare (Databases.Connection (Worker), Find, "SELECT id, name, password, stamp FROM accounts WHERE name = ?1");
         Bind (Find, 1, Name);
         if Password'Length in 1..MAX_PASSWORD and then Next_Row (Find) then
            if Sparrow.Crypto.Verify_Password (Password, Str (Text (Find, "password"))) then
               Id    := Integer_Value (Find, "id");
               Stamp := Natural (Integer_Value (Find, "stamp"));
               Found := To_Str_Unbound (Str (Text (Find, "name")));
               Prepare (Databases.Connection (Worker), Touch, "UPDATE accounts SET last_login = unixepoch() WHERE id = ?1");
               Bind (Touch, 1, Id);
               Run (Touch);
            end if;
         elsif Sparrow.Crypto.Verify_Password ("", DECOY_HASH) then
            null;
         end if;
      end;

   function Change_Asked return Boolean is (Sparrow.Environment (ACCOUNT_NAME, Default => "")'Length > 0);

   procedure Change_From_Environment is
      NAME     : constant Str := Sparrow.Environment (ACCOUNT_NAME, Default => "");
      PASSWORD : constant Str := Sparrow.Environment (NEW_PASSWORD, Default => "");
      Db       : Database;
      Change   : Statement;
      begin
         if not Valid_Name (NAME) then
            raise Constraint_Error with "an account name is 1 to 32 letters, digits, dashes or underscores";
         end if;
         Open (Db, DATABASE_PATH);
         Apply_Migrations (Db, STEPS);
         if Sparrow.Environment (REMOVE, Default => "") = "yes" then
            Prepare (Db, Change, "DELETE FROM accounts WHERE name = ?1");
            Bind (Change, 1, Str_UTF8 (NAME));
         else
            if PASSWORD'Length not in MIN_PASSWORD..MAX_PASSWORD then
               raise Constraint_Error with "a password is 8 to 200 characters";
            end if;
            Prepare (Db, Change, "INSERT INTO accounts (name, password) VALUES (?1, ?2) "
                                 & "ON CONFLICT (name) DO UPDATE SET password = excluded.password, stamp = stamp + 1");
            Bind (Change, 1, Str_UTF8 (NAME));
            Bind (Change, 2, Str_UTF8 (New_Hash (PASSWORD)));
         end if;
         Run (Change);
         if Changes (Db) = 0 then
            raise Constraint_Error with "there is no such account";
         end if;
         Close (Db);
      end;

end;
