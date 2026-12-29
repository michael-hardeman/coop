with Ada.Exceptions;
with Sparrow.Telemetry;
with Coop_Images;
with Coop_Units; use Coop_Units;

package body Coop_Updates is

   IMAGE_KEY : constant Str := "Image=";
   TRACK_KEY : constant Str := "X-Coop-Track=";

   -------------
   -- Reading --
   -------------

   function Valid_Tag (Tag : Str) return Boolean is
      begin
         if Tag'Length not in 1..MAX_TRACK or else Tag (Tag'First) in '.' | '-' then return False; end if;
         for Item of Tag loop
            if Item not in 'a'..'z' | 'A'..'Z' | '0'..'9' | '.' | '_' | '-' then return False; end if;
         end loop;
         return True;
      end;

   function Value_After (Line, Key : Str) return Str is (Trim (Line (Line'First + Key'Length..Line'Last), Both));

   function Pin_Of (Content : Str) return Image_Pin is
      Result : Image_Pin;
      Track  : Str_Unbound;
      Cursor : Positive := Content'First;
      begin
         while Cursor <= Content'Last loop
            declare
               LINE : constant Str := Trim (Slice (Content, Next_Line (Content, Cursor)), Both);
            begin
               if Starts_With (LINE, IMAGE_KEY) and then Length (Result.Image) = 0 then
                  Result.Image := To_Str_Unbound (Value_After (LINE, IMAGE_KEY));
               elsif Starts_With (LINE, TRACK_KEY) then
                  Track := To_Str_Unbound (Value_After (LINE, TRACK_KEY));
               end if;
            end;
         end loop;
         declare
            IMAGE  : constant Str     := To_Str (Result.Image);
            AT_IT  : constant Natural := Index (IMAGE, "@");
            NAME   : constant Str     := (if AT_IT = 0 then IMAGE else IMAGE (IMAGE'First..AT_IT - 1));
            PINNED : constant Str     := (if AT_IT = 0 then "" else IMAGE (AT_IT + 1..IMAGE'Last));
            TAG    : constant Str     := To_Str (Track);
         begin
            if NAME'Length > 0 and then Coop_Images.Valid_Reference (NAME)
               and then not Ends_With (NAME, ".build") and then not Ends_With (NAME, ".image")
               and then not Starts_With (NAME, "localhost/")
            then
               Result.Tracked := To_Str_Unbound (if Valid_Tag (TAG) then Coop_Images.Repository_Of (NAME) & ":" & TAG
                                                 else Coop_Images.Tagged (NAME));
               if Coop_Images.Is_Digest (PINNED) then
                  Result.Digest := To_Str_Unbound (PINNED);
               end if;
            end if;
         end;
         return Result;
      end;

   -----------
   -- Known --
   -----------

   type Known_Image is record
         Tracked : Str_Unbound;
         Digest  : Str_Unbound;
         Version : Str_Unbound;
      end record;

   type Known_Array is array (1..MAX_IMAGES) of Known_Image;

   protected Known is
      procedure Put  (Item : Known_Image);
      procedure Find (Tracked : Str; Item : in out Known_Image; Found : in out Boolean);
      procedure Mark (Time : Unix_Seconds);
      function  Last return Unix_Seconds;
   private
      Items   : Known_Array;
      Count   : Natural      := 0;
      Checked : Unix_Seconds := 0;
   end;

   protected body Known is
      procedure Put (Item : Known_Image) is
         begin
            for I in 1..Count loop
               if To_Str (Items (I).Tracked) = To_Str (Item.Tracked) then
                  Items (I) := Item;
                  return;
               end if;
            end loop;
            if Count < MAX_IMAGES then
               Count         := Count + 1;
               Items (Count) := Item;
            end if;
         end;
      procedure Find (Tracked : Str; Item : in out Known_Image; Found : in out Boolean) is
         begin
            Found := False;
            for I in 1..Count loop
               if To_Str (Items (I).Tracked) = Tracked then
                  Item  := Items (I);
                  Found := True;
                  return;
               end if;
            end loop;
         end;
      procedure Mark (Time : Unix_Seconds) is
         begin
            Checked := Time;
         end;
      function Last return Unix_Seconds is (Checked);
   end;

   ------------
   -- Advice --
   ------------

   function Advise (Content : Str) return Advice is
      PIN    : constant Image_Pin := Pin_Of (Content);
      Result : Advice;
      Item   : Known_Image;
      Found  : Boolean := False;
      begin
         if Length (PIN.Tracked) = 0 then return Result; end if;
         Result.Tracked := PIN.Tracked;
         if Length (PIN.Digest) = 0 then
            Result.Kind := Not_Pinned;
            return Result;
         end if;
         Known.Find (To_Str (PIN.Tracked), Item, Found);
         if Found and then To_Str (Item.Digest) /= To_Str (PIN.Digest) then
            Result.Kind    := Newer_Image;
            Result.Latest  := Item.Digest;
            Result.Version := Item.Version;
         end if;
         return Result;
      end;

   function Only_Image_Changed (Original, Content : Str) return Boolean is
      Old_Cursor : Positive := Original'First;
      New_Cursor : Positive := Content'First;
      Changed    : Natural  := 0;
      begin
         while Old_Cursor <= Original'Last or else New_Cursor <= Content'Last loop
            if Old_Cursor > Original'Last or else New_Cursor > Content'Last then return False; end if;
            declare
               OLD_LINE : constant Str := Slice (Original, Next_Line (Original, Old_Cursor));
               NEW_LINE : constant Str := Slice (Content, Next_Line (Content, New_Cursor));
            begin
               if OLD_LINE /= NEW_LINE then
                  if not Starts_With (Trim (OLD_LINE, Both), IMAGE_KEY)
                     or else not Starts_With (Trim (NEW_LINE, Both), IMAGE_KEY)
                  then
                     return False;
                  end if;
                  Changed := Changed + 1;
               end if;
            end;
         end loop;
         return Changed = 1;
      end;

   -- The lines systemd reads: comments and blank lines left out, so an update may also refresh a comment
   -- (such as the date a pin was made) without counting as a second change.
   function Settings_Of (Content : Str) return Str is
      Result : Str_Unbound;
      Cursor : Positive := Content'First;
      begin
         while Cursor <= Content'Last loop
            declare
               LINE : constant Str := Slice (Content, Next_Line (Content, Cursor));
               BARE : constant Str := Trim (LINE, Both);
            begin
               if BARE'Length > 0 and then BARE (BARE'First) not in '#' | ';' then
                  Append (Result, LINE & LF);
               end if;
            end;
         end loop;
         return To_Str (Result);
      end;

   -- The tracked reference includes the repository (and the tag, without X-Coop-Track), so an equal Tracked
   -- means the same image; the digest must be the registry's own answer for it, and Pin_Of reads the first
   -- Image= line, so a second one changed instead leaves the old digest and is refused.
   function Applies_Update (Original, Content : Str) return Boolean is
      OLD     : constant Str       := Normalize (Original);
      NEW_ONE : constant Str       := Normalize (Content);
      SAID    : constant Advice    := Advise (OLD);
      OLD_PIN : constant Image_Pin := Pin_Of (OLD);
      NEW_PIN : constant Image_Pin := Pin_Of (NEW_ONE);
      begin
         return SAID.Kind = Newer_Image
                and then Length (SAID.Latest) > 0
                and then To_Str (NEW_PIN.Digest) = To_Str (SAID.Latest)
                and then To_Str (NEW_PIN.Tracked) = To_Str (OLD_PIN.Tracked)
                and then Only_Image_Changed (Settings_Of (OLD), Settings_Of (NEW_ONE));
      end;

   function Update_Note (Content : Str) return Str is
      SAID  : constant Advice    := Advise (Content);
      PIN   : constant Image_Pin := Pin_Of (Content);
      IMAGE : constant Str       := To_Str (PIN.Image);
      AT_IT : constant Natural   := Index (IMAGE, "@");
      NAME  : constant Str       := (if AT_IT = 0 then IMAGE else IMAGE (IMAGE'First..AT_IT - 1));
      begin
         if SAID.Kind /= Newer_Image then return ""; end if;
         return "update available: " & To_Str (SAID.Tracked) & " now points at " & To_Str (SAID.Latest)
                & (if Length (SAID.Version) = 0 then "" else " (version " & To_Str (SAID.Version) & ")")
                & "; to apply it write Image=" & NAME & "@" & To_Str (SAID.Latest);
      end;

   function Checked_Ago return Str is
      LAST : constant Unix_Seconds := Known.Last;
      Now  : Unix_Seconds          := 0;
      begin
         if LAST = 0 then return "images not checked yet"; end if;
         Read_Clock (Now);
         declare
            MINUTES : constant Long := Long'Max (0, Long (Now - LAST) / 60);
         begin
            return "images checked "
                   & (if MINUTES < 1 then "just now"
                      elsif MINUTES < 60 then Trim (Image (MINUTES), Both) & " min ago"
                      else Trim (Image (MINUTES / 60), Both) & " h ago");
         end;
      end;

   --------------
   -- Checking --
   --------------

   protected Control is
      procedure Ask_Stop;
      function  Stopping return Boolean;
   private
      Asked : Boolean := False;
   end;

   protected body Control is
      procedure Ask_Stop is
         begin
            Asked := True;
         end;
      function Stopping return Boolean is (Asked);
   end;

   procedure Check_Unit (Name : Str; Done : in out Name_List; Count : in out Natural) is
      PIN     : constant Image_Pin := Pin_Of (Read (Name));
      TRACKED : constant Str := To_Str (PIN.Tracked);
      Item    : Known_Image;
      Found   : Boolean      := False;
      begin
         if TRACKED'Length = 0 or else Length (PIN.Digest) = 0 then return; end if;
         for I in 1..Count loop
            if To_Str (Done (I)) = TRACKED then return; end if;
         end loop;
         Count        := Count + 1;
         Done (Count) := PIN.Tracked;
         Coop_Images.Look_Up (TRACKED, Item.Digest, Item.Version, Found);
         if Found then
            Item.Tracked := PIN.Tracked;
            Known.Put (Item);
         else
            Sparrow.Telemetry.Warning ("could not look up " & TRACKED & " for " & Name);
         end if;
      end;

   procedure Check_All is
      UNITS : constant Name_List := Names;
      Done  : Name_List (1..UNITS'Length);
      Count : Natural            := 0;
      Now   : Unix_Seconds       := 0;
      begin
         for Unit of UNITS loop
            exit when Control.Stopping;
            declare
               NAME : constant Str := To_Str (Unit);
            begin
               if Kind_Of (NAME) in Container_Unit | Image_Unit then
                  Check_Unit (NAME, Done, Count);
               end if;
            exception
               when Error : others =>
                  Sparrow.Telemetry.Warning ("image check of " & NAME & " failed: "
                                             & To_Str (Ada.Exceptions.Exception_Message (Error)));
            end;
         end loop;
         Read_Clock (Now);
         Known.Mark (Now);
      end;

   task Checker is
      entry Halt;
   end;

   -- Seconds before the first check after Coop starts; the red team sets it short so updates are known at once.
   function First_Check return Duration is
      begin
         return Duration'Max (1.0, Duration (Natural'Value (To_String (Sparrow.Environment ("COOP_FIRST_CHECK", Default => "60")))));
      exception
         when Constraint_Error => return 60.0;
      end;

   task body Checker is
      Wait : Duration := First_Check;
      begin
         loop
            exit when Control.Stopping;
            select
               accept Halt;
               exit;
            or
               delay Wait;
            end select;
            exit when Control.Stopping;
            begin
               Check_All;
            exception
               when Error : others =>
                  Sparrow.Telemetry.Error ("image update check failed: "
                                           & To_Str (Ada.Exceptions.Exception_Information (Error)));
            end;
            Wait := CHECK_EVERY;
         end loop;
      end;

   procedure Stop is
      begin
         Control.Ask_Stop;
         select
            Checker.Halt;
         or
            delay 1.0;
         end select;
      exception
         when Tasking_Error => null;
      end;

end;
