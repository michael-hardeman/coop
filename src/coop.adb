with Coop_Accounts;
with Coop_Health;
with Coop_Updates;
with Coop_Pages;   use Coop_Pages;
with Sparrow;      use Sparrow;
with Sparrow.Http; use Sparrow.Http;

----------
-- Coop --
----------

procedure Coop is
   SHARE    : constant Str := Sparrow.Environment ("COOP_SHARE", Default => ".");
   HOOKS    : constant Worker_Hooks :=
      (On_Start => Coop_Accounts.Open_Connection'Access, On_Stop => Coop_Accounts.Close_Connection'Access);
   ATTEMPTS : constant Limit := Per_Key (Rate => 0.1, Burst => 5, Key => Client_Key'Access);
   Routes   : Router (Capacity => 40);
   begin
      if Coop_Accounts.Change_Asked then
         Coop_Accounts.Change_From_Environment;
         Coop_Health.Stop;
         Coop_Updates.Stop;
         return;
      end if;

      Load_Views (Compose (SHARE, "templates"));

      Add (Routes, Get,  "/login",                Login_Form'Access);
      Add (Routes, Post, "/login",                Wrap (ATTEMPTS, Login'Access));
      Add (Routes, Post, "/logout",               Logout'Access);
      Add (Routes, Get,  "/sites/root.crt",       Root_Certificate'Access);
      Add (Routes, Get,  "/static/*file",         Folder (Compose (SHARE, "public"), Max_Age => 3600));

      Add (Routes, Get,  "/",                     Signed (Index'Access));
      Add (Routes, Get,  "/new",                  Signed (New_Unit'Access));
      Add (Routes, Post, "/units",                Signed (Create'Access));
      Add (Routes, Get,  "/units/:name",          Signed (Show'Access));
      Add (Routes, Post, "/units/:name",          Signed (Save'Access));
      Add (Routes, Get,  "/units/:name/status",   Signed (Unit_Status'Access));
      Add (Routes, Get,  "/units/:name/logs",     Signed (Unit_Logs'Access));
      Add (Routes, Post, "/units/:name/:action",  Signed (Act'Access));
      Add (Routes, Get,  "/fragments/units",      Signed (Unit_Rows'Access));
      Add (Routes, Get,  "/secrets",              Signed (Secrets_Page'Access));
      Add (Routes, Post, "/secrets",              Signed (Secret_Save'Access));
      Add (Routes, Post, "/secrets/:name/delete", Signed (Secret_Delete'Access));
      Add (Routes, Get,  "/sites",                Signed (Sites_Page'Access));
      Add (Routes, Post, "/sites",                Signed (Site_Save'Access));
      Add (Routes, Post, "/sites/:name/delete",   Signed (Site_Delete'Access));
      Add (Routes, Get,  "/health",               Signed (Health_Page'Access));
      Add (Routes, Get,  "/fragments/health",     Signed (Health_Fragment'Access));
      Add (Routes, Get,  "/assistant",            Signed (Assistant_History'Access));
      Add (Routes, Post, "/assistant",            Signed (Assistant_Say'Access));
      Add (Routes, Post, "/assistant/answer",     Signed (Assistant_Answer'Access));
      Add (Routes, Post, "/assistant/reset",      Signed (Assistant_Reset'Access));

      Run (From_Environment, Routes, HOOKS);
      Coop_Health.Stop;
      Coop_Updates.Stop;
   end;
