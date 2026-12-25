with Unchecked_Deallocation;

package body Coop_Json is

   procedure Deallocate is new Unchecked_Deallocation (Document, Tree);

   function Parse (Source : Str) return Tree is
      NODES  : constant Node_Index := Node_Index (Integer'Min (Source'Length / 2 + 64, 2 ** 20));
      Result : Tree                := new Document (Node_Capacity => NODES, Text_Capacity => Source'Length + 64);
      Valid  : Boolean             := False;
      begin
         Parse (Result.all, Source, Valid);
         if not Valid then Deallocate (Result); end if;
         return Result;
      end;

   procedure Free (This : in out Tree) is
      begin
         if This /= null then Deallocate (This); end if;
      end;

   function Field (Source : Str; Name : Str_UTF8) return Str is
      Item : Tree := Parse (Source);
      begin
         if Item = null then return ""; end if;
         declare
            RESULT : constant Str := Str (Text (Item.all, Name));
         begin
            Free (Item);
            return RESULT;
         end;
      end;

   function Number (Source : Str; Name : Str_UTF8) return Long is
      Item : Tree := Parse (Source);
      begin
         if Item = null then return 0; end if;
         declare
            RESULT : constant Long := Integer_Value (Item.all, Name);
         begin
            Free (Item);
            return RESULT;
         end;
      end;

end;
