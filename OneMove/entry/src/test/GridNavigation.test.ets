import { describe, it, expect } from '@ohos/hypium';
import { focusAfterRowMove } from '../main/ets/engine/GridNavigation';

export default function gridNavigationTest() {
  describe('gridNavigation', () => {
    it('moves one row up and down in a 3x3 grid', 0, () => {
      expect(focusAfterRowMove(4, 9, 3, -1)).assertEqual(1);
      expect(focusAfterRowMove(4, 9, 3, 1)).assertEqual(7);
    });
    it('wraps around at the top and bottom rows', 0, () => {
      expect(focusAfterRowMove(1, 9, 3, -1)).assertEqual(7);
      expect(focusAfterRowMove(7, 9, 3, 1)).assertEqual(1);
    });
    it('lands on the last tile when the last row is incomplete', 0, () => {
      expect(focusAfterRowMove(4, 7, 3, 1)).assertEqual(6);
    });
    it('leaves the focus alone for degenerate inputs', 0, () => {
      expect(focusAfterRowMove(2, 0, 3, 1)).assertEqual(2);
      expect(focusAfterRowMove(2, 9, 0, 1)).assertEqual(2);
    });
  });
}
