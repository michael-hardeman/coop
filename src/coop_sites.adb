with Coop_Settings;
with Coop_Commands; use Coop_Commands;

package body Coop_Sites is

   HOME      : constant Str := Sparrow.Environment ("HOME");
   SUFFIX    : constant Str := Sparrow.Environment ("COOP_DOMAIN",    Default => "home.arpa");
   DNS       : constant Str := Sparrow.Environment ("COOP_DNS_ADDRESS", Default => "");
   CADDY     : constant Str := Sparrow.Environment ("COOP_CADDY_DIR",
                                                    Default => Sparrow.Environment ("COOP_VOLUMES", Default => HOME & "/volumes") & "/caddy");
   PROXY     : constant Str := Sparrow.Environment ("COOP_CADDY_NAME", Default => "caddy");
   STORE     : constant Str := Sparrow.Environment ("COOP_SITES",     Default => Coop_Settings.Setting_File ("sites"));
   CADDYFILE : constant Str := CADDY & "/etc/Caddyfile";

   function Domain return Str is (SUFFIX);

   function DNS_Address return Str is (DNS);

   function Address_Of (Name : Str) return Str is ("https://" & Name & "." & SUFFIX);

   function Root_Certificate return Str is (CADDY & "/data/caddy/pki/authorities/local/root.crt");

   function Valid_Name (Name : Str) return Boolean is
      begin
         if Name'Length not in 1..MAX_LABEL or else Name (Name'First) = '-' or else Name (Name'Last) = '-' then
            return False;
         end if;
         for Item of Name loop
            if not (Is_Digit (Item) or Is_Lower (Item) or Item = '-') then return False; end if;
         end loop;
         return True;
      end;

   function Valid_Port (Port : Long) return Boolean is (Port in 1..65_535 and then Port not in 80 | 443);

   -------------
   -- Storage --
   -------------

   function Read_Text (Path : Str) return Str is
      begin
         if not Is_File (Path) then return ""; end if;
         declare
            Text : Str (1..Natural (Size (Path)));
            GOT  : constant Natural := Read_Part (Path, 0, Text'Address, Text'Length);
         begin
            return Text (1..GOT);
         end;
      end;

   procedure Write_Text (Path, Text : Str) is
      TEMPORARY : constant Str := Path & ".tmp";
      File      : File_Handle  := Create_File (TEMPORARY);
      begin
         Write_File (File, Text);
         Close_File (File);
         if not Rename (TEMPORARY, Path) then
            Delete_File (TEMPORARY);
            raise Use_Error with "cannot replace " & To_String (Path);
         end if;
      end;

   function Parent (Path : Str) return Str is (Path (Path'First..Index (Path, "/", Going => Backward) - 1));

   function List return Site_List is
      TEXT   : constant Str := Read_Text (STORE);
      Result : Site_List (1..MAX_SITES);
      Total  : Natural  := 0;
      Cursor : Positive := TEXT'First;
      begin
         while Cursor <= TEXT'Last and then Total < MAX_SITES loop
            declare
               LINE  : constant Str     := Trim (Slice (TEXT, Next_Line (TEXT, Cursor)), Both);
               SPACE : constant Natural := Index (LINE, " ");
               Port  : Long             := 0;
               Valid : Boolean          := False;
            begin
               if SPACE > 0 then
                  Parse_Decimal (Trim (LINE (SPACE + 1..LINE'Last), Both), Port, Valid);
                  if Valid and then Valid_Port (Port) and then Valid_Name (LINE (LINE'First..SPACE - 1)) then
                     Total          := Total + 1;
                     Result (Total) := (Name => To_Str_Unbound (LINE (LINE'First..SPACE - 1)), Port => Natural (Port));
                  end if;
               end if;
            end;
         end loop;
         return Result (1..Total);
      end;

   procedure Save (Sites : Site_List) is
      Text  : Str_Unbound;
      Held  : Site;
      Sort  : Site_List := Sites;
      Place : Natural;
      begin
         for I in 2..Sort'Last loop
            Held  := Sort (I);
            Place := I - 1;
            while Place >= Sort'First and then Held.Name < Sort (Place).Name loop
               Sort (Place + 1) := Sort (Place);
               Place            := Place - 1;
            end loop;
            Sort (Place + 1) := Held;
         end loop;
         for Item of Sort loop
            Append (Text, To_Str (Item.Name) & " " & Trim (Image (Integer (Item.Port)), Both) & LF);
         end loop;
         Create_Path (Parent (STORE));
         Write_Text (STORE, To_Str (Text));
      end;

   -----------
   -- Caddy --
   -----------

   function Caddy_Config (Sites : Site_List) return Str is
      Text : Str_Unbound := To_Str_Unbound ("{" & LF & HT & "local_certs" & LF & HT & "skip_install_trust" & LF & "}" & LF);
      begin
         for Item of Sites loop
            Append (Text, LF & To_Str (Item.Name) & "." & SUFFIX & " {" & LF
                          & HT & "reverse_proxy 127.0.0.1:" & Trim (Image (Integer (Item.Port)), Both) & LF
                          & "}" & LF);
         end loop;
         return To_Str (Text);
      end;

   function Proxy_Running return Boolean is
      Call   : Command;
      Output : Buffer;
      Code   : Integer := 0;
      begin
         Add (Call, "podman");
         Add (Call, "container");
         Add (Call, "inspect");
         Add (Call, "--format");
         Add (Call, "{{.State.Running}}");
         Add (Call, "--");
         Add (Call, PROXY);
         Run (Call, Output, Code);
         declare
            RUNNING : constant Boolean := Code = 0 and then Starts_With (Content (Output), "true");
         begin
            Free (Output);
            return RUNNING;
         end;
      end;

   procedure Apply (Output : in out Buffer; Succeeded : in out Boolean) is
      Call : Command;
      Code : Integer := 0;
      begin
         Create_Path (Parent (CADDYFILE));
         Write_Text (CADDYFILE, Caddy_Config (List));
         Succeeded := True;
         if not Proxy_Running then return; end if;
         Add (Call, "podman");
         Add (Call, "exec");
         Add (Call, PROXY);
         Add (Call, "caddy");
         Add (Call, "reload");
         Add (Call, "--config");
         Add (Call, "/etc/caddy/Caddyfile");
         Add (Call, "--adapter");
         Add (Call, "caddyfile");
         Run (Call, Output, Code);
         Succeeded := Code = 0;
      end;

   procedure Set (Name : Str; Port : Natural; Output : in out Buffer; Succeeded : in out Boolean) is
      CURRENT : constant Site_List := List;
      Changed : Site_List (1..CURRENT'Length + 1);
      Total   : Natural := 0;
      begin
         for Item of CURRENT loop
            if To_Str (Item.Name) /= Name then
               Total           := Total + 1;
               Changed (Total) := Item;
            end if;
         end loop;
         Total           := Total + 1;
         Changed (Total) := (Name => To_Str_Unbound (Name), Port => Port);
         Save (Changed (1..Total));
         Apply (Output, Succeeded);
      end;

   procedure Remove (Name : Str; Output : in out Buffer; Succeeded : in out Boolean) is
      CURRENT : constant Site_List := List;
      Changed : Site_List (1..CURRENT'Length);
      Total   : Natural := 0;
      begin
         for Item of CURRENT loop
            if To_Str (Item.Name) /= Name then
               Total           := Total + 1;
               Changed (Total) := Item;
            end if;
         end loop;
         Save (Changed (1..Total));
         Apply (Output, Succeeded);
      end;

end;
